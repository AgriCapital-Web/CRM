import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Link } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { useRealtime } from "@/hooks/useRealtime";
import { useAuth } from "@/hooks/useAuth";
import { calculateMonthlyInstallmentForecast } from "@/lib/monthlyInstallmentForecast";
import { PERMISSIONS } from "@/lib/roles";
import { usePermissions } from "@/hooks/usePermissions";
import { formatStructuredPersonName, formatStructuredTablePersonName, formatTablePersonName, matchesAccentInsensitive } from "@/lib/utils";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Progress } from "@/components/ui/progress";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { MetricProgressList } from "@/components/common/MetricProgressList";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import {
  Users, Sprout, CreditCard, AlertCircle, MapPin, Bell, Award, Plus, UserPlus, UserRoundPlus,
  FileCheck, Search, Target, Tractor, LandPlot, CheckCircle2, ChevronRight, Lock
} from "lucide-react";

const money = (n: number) => {
  const value = Number(n || 0);
  if (Math.abs(value) >= 1_000_000) return new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 2, minimumFractionDigits: 2 }).format(value / 1_000_000) + " M";
  if (Math.abs(value) >= 1_000) return new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 1 }).format(value / 1_000) + " k";
  return new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 0 }).format(value) + " XOF";
};

const num = (n: number) => new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 2 }).format(Number(n || 0));
const visibleProgress = (value: number) => { const safe = Number(value); return Number.isFinite(safe) && safe > 0 ? Math.max(2.5, Math.min(100, safe)) : 0; };
const normalizeGeoName = (value: unknown) => String(value || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase("fr-FR").replace(/[^a-z0-9]+/g, " ").trim();
const REGION_CODES: Record<string,string> = {"haut-sassandra":"HSA","agneby-tiassa":"AGT","bafing":"BAF","bagoue":"BAG","belier":"BEL","bere":"BER","bounkani":"BOU","cavally":"CAV","folon":"FOL","gbeke":"GBE","gbokle":"GBK","goh":"GOH","gontougo":"GON","grands-ponts":"GPO","guemon":"GUE","hambol":"HAM","iffou":"IFF","indenie-djuablin":"IDJ","kabadougou":"KAB","la-me":"LME","loh-djiboua":"LDJ","marahoue":"MAR","moronou":"MOR","n-zi":"NZI","nawa":"NAW","poro":"POR","san-pedro":"SPD","sud-comoe":"SCO","tchologo":"TCH","tonkpi":"TON","worodougou":"WOR","abidjan":"ABJ","yamoussoukro":"YAM","diaspora":"DIA"};
const getRegionCode = (name:string) => REGION_CODES[normalizeGeoName(name).replace(/ /g,"-")] || normalizeGeoName(name).split(" ").filter(Boolean).map((part:string)=>part[0]).join("").slice(0,3).toUpperCase();
type MonthlyGeoRecord = {
  id?: string | null;
  est_actif?: boolean | null;
  nom?: string | null;
  region_id?: string | null;
  departement_id?: string | null;
  district_id?: string | null;
  sous_prefecture_id?: string | null;
  localite?: string | null;
  village_nom?: string | null;
  village?: string | null;
  commercial_id?: string | null;
  created_by?: string | null;
  parcelle_id?: string | null;
  superficie_ha?: number | string | null;
};
type MonthlyZoneAssignment = {
  user_id?: string | null;
  zone_type?: string | null;
  zone_id?: string | null;
  created_at?: string | null;
};
type MonthlyProfileLocation = {
  id?: string | null;
  user_id?: string | null;
};
type MonthlyZoneScore = { id: string; nom: string; niveau: "Région" | "District"; score: number; sales: number; salesHa: number; interventions: number; interventionsHa: number; };
type MonthlyTeamScore = { id: string; nom: string; type: string; score: number; sales: number; salesHa: number; interventions: number; interventionsHa: number };

// AgriCapital est un compte interne, jamais un client commercial, même si un ancien enregistrement est mal catégorisé.
const isAgriCapitalInternal = (client: any) => /agricapital/i.test(String(client?.nom_complet || client?.nom || "").trim());

const today = () => {
  const d = new Date();
  d.setHours(0, 0, 0, 0);
  return d;
};

const fetchAllDashboardPages = async (query: any, pageSize = 1000) => {
  const rows: any[] = [];
  for (let offset = 0; ; offset += pageSize) {
    const { data, error } = await query.range(offset, offset + pageSize - 1);
    if (error) throw error;
    const page = data || [];
    rows.push(...page);
    if (page.length < pageSize) break;
  }
  return { data: rows, error: null };
};

const runDashboardTasks = async (tasks: Array<() => Promise<any>>, batchSize = 8) => {
  const results: any[] = [];
  for (let index = 0; index < tasks.length; index += batchSize) {
    const batch = tasks.slice(index, index + batchSize);
    const settled = await Promise.allSettled(batch.map(task => task()));
    settled.forEach((result, batchIndex) => {
      if (result.status === "fulfilled") {
        results.push(result.value);
        return;
      }
      const error = result.reason;
      console.warn("[Dashboard] Une source de données est indisponible", {
        taskIndex: index + batchIndex,
        message: error instanceof Error ? error.message : String(error || "Erreur inconnue"),
      });
      // Une table ou une permission indisponible ne doit pas empêcher
      // l'affichage des autres indicateurs du tableau de bord.
      results.push({ data: [], error });
    });
  }
  return results;
};

const PlantationsMap = lazy(() => import("@/components/dashboard/PlantationsMap").then(m => ({ default: m.PlantationsMap })));

// Dernier calcul du tableau de bord, gardé en mémoire : revenir sur la page réaffiche aussitôt les chiffres,
// puis ils sont actualisés discrètement en arrière-plan (jamais d'écran de chargement bloquant).
type DashboardSnapshot = { userId: string; at: number; data: Record<string, any> };
let dashboardSnapshot: DashboardSnapshot | null = null;
const SNAPSHOT_FRESH_MS = 60_000;

const Dashboard = () => {
  const { profile, userRoles } = useAuth();
  const { can, capabilities } = usePermissions();

  // Les comptes PDG/DG ne doivent jamais être redirigés vers le tableau de bord client.
  const isExecutive = userRoles.some((role) => role === "pdg" || role === "dg");
  const isClientOnly = capabilities.clientOnly && !isExecutive;
  const canDashboardExecutiveFinance = can("finance.view");
  const canCommercialTeamPerformance = can("parametres.manage_teams");
  const canTechnicalTeamPerformance = can("parametres.manage_teams");

  const canClients = can(PERMISSIONS.VIEW_CLIENTS);
  const canLeads = can(PERMISSIONS.VIEW_LEADS);
  const canOwners = can(PERMISSIONS.VIEW_PROPRIETAIRES);
  const canValidateOwners = can("proprietaires.validate");
  const canParcelles = can(PERMISSIONS.VIEW_PARCELLES);
  const canPlantations = can(PERMISSIONS.VIEW_PLANTATIONS);
  const canPayments = can(PERMISSIONS.VIEW_PAIEMENTS);
  const canFinance = can(PERMISSIONS.VIEW_RAPPORTS_FINANCIERS);
  const canTechnical = can(PERMISSIONS.VIEW_RAPPORTS_TECHNIQUES);
  const canCommissions = can(PERMISSIONS.VIEW_COMMISSIONS);
  const canPortfolios = can(PERMISSIONS.VIEW_PORTEFEUILLES);
  const canTickets = can(PERMISSIONS.VIEW_TICKETS);
  const canCreateAcquisition = can(PERMISSIONS.CREATE_ACQUISITION);
  const canValidateDocuments = can(PERMISSIONS.VALIDATE_PAYMENTS) || can("acquisitions.validate") || can("clients.validate");
  const canViewIndependentServiceCustomers = capabilities.independentServiceCustomers;
  const canViewIndependentServiceProformas = capabilities.independentServiceProformas;
  const canViewIndependentServiceItems = capabilities.independentServiceItems;

  const cached = dashboardSnapshot && dashboardSnapshot.userId === (profile?.user_id || profile?.id || "") ? dashboardSnapshot : null;
  const [loading, setLoading] = useState(!cached);

  const [stats, setStats] = useState(cached?.data.stats ?? {
    clients: 0,
    commercialClients: 0,
    clientsActive: 0,
    clientsOverdue: 0,
    clientsSuspended: 0,
    clientsPendingValidation: 0,
    salesPendingValidation: 0,
    leads: 0,
    prospects: 0,
    leadsNew: 0,
    leadsConverted: 0,
    prospectsConverted: 0,
    leadsFollowup: 0,
    conversionRate: 0,
    prospectsConversionRate: 0,
    ownerAreaHa: 0,
    partnershipTotalHa: 0,
    activePartnershipConventions: 0,
    partnershipParcelCount: 0,
    partnershipPlantedHa: 0,
    partnershipRemainingHa: 0,
    partnerOwnerAreaHa: 0,
    partnerOwnerPlantedHa: 0,
    partnerOwnerRemainingHa: 0,
    agriCapitalAreaHa: 0,
    agriCapitalSoldToClientsHa: 0,
    foncierPlantedHa: 0,
    foncierRemainingHa: 0,
    clientParcelCount: 0,
    clientParcelAreaHa: 0,
    settledClients: 0,
    internalPlantations: 0,
    internalAreaHa: 0,
    internalPlantedHa: 0,
    internalRemainingHa: 0,
    plantations: 0,
    plantedHa: 0,
    engagedHa: 0,
    remainingHa: 0,
    production: 0,
    productionHa: 0,
    collected: 0,
    overdueCount: 0,
    overdueAmount: 0,
    dueAmount: 0,
    recoveryRate: 0,
    documentsPending: 0,
    proprietaires: 0,
    ownersPendingValidation: 0,
    parcelles: 0,
    proprietaireParcelles: 0,
    beneficiaries: 0,
    activeContracts: 0,
    preActivationContracts: 0,
    installationContracts: 0,
    productionContracts: 0,
    avgProgress: 0,
    avgDaysRemaining: null as number | null,
    commissions: 0,
    portfolio: 0,
    forecastRevenue: 0,
    monthlyForecast: 0,
    monthlyCollected: 0,
    monthlyCollectionRate: 0,
    plantingTargetHa: 0,
    patrimoineTotalHa: 0,
    clientCredit: 0,
    independentCustomers: 0,
    independentProformas: 0,
    independentAcceptedProformas: 0,
    independentServiceAreaHa: 0,
    independentServicePipelineAmount: 0,
  });

  const [recentClients, setRecentClients] = useState<any[]>(cached?.data.recentClients ?? []);
  const [recentPayments, setRecentPayments] = useState<any[]>(cached?.data.recentPayments ?? []);
  const [recentSearch, setRecentSearch] = useState("");
  const filteredRecentClients = useMemo(() => {
    const q = recentSearch.trim();
    return q ? recentClients.filter((item: any) => [
      formatStructuredPersonName(item.nom, item.prenoms), item.nom_complet, item.id_unique,
      item.telephone, item.email, item.statut,
    ].some((value) => matchesAccentInsensitive(value, q))) : recentClients;
  }, [recentClients, recentSearch]);
  const filteredRecentPayments = useMemo(() => {
    const q = recentSearch.trim();
    return q ? recentPayments.filter((item: any) => [
      item.client_nom, item.client_email, item.reference, item.reference_paiement,
      item.montant_paye, item.montant, item.mode_paiement, item.statut,
    ].some((value) => matchesAccentInsensitive(value, q))) : recentPayments;
  }, [recentPayments, recentSearch]);
  const [monthly, setMonthly] = useState<any[]>(cached?.data.monthly ?? []);
  const [offerPerformance, setOfferPerformance] = useState<any[]>(cached?.data.offerPerformance ?? []);
  const [cycle, setCycle] = useState<any[]>(cached?.data.cycle ?? []);
  const [technicalMetrics, setTechnicalMetrics] = useState(cached?.data.technicalMetrics ?? { contractedHa: 0, plantedHa: 0, surfaceRate: 0, plantsPlanned: 0, plantsInstalled: 0, plantRate: 0, successRateAverage: 0, successRateReported: 0, nonconformingStages: 0, interventionsTotal: 0, interventionsDone: 0, interventionsLate: 0, visitReports: 0, followupsOverdue: 0, visitsDue: 0, gpsMissing: 0, plantationsTotal: 0, openTickets: 0, criticalTickets: 0 });
  const [alerts, setAlerts] = useState<any[]>(cached?.data.alerts ?? []);
  const [topClients, setTopClients] = useState<any[]>(cached?.data.topClients ?? []);
  const [regional, setRegional] = useState<any[]>(cached?.data.regional ?? []);
  const [regionalRankings, setRegionalRankings] = useState<{ commercial: any[]; technical: any[]; land: any[] }>({ commercial: [], technical: [], land: [] });
  const [selectedZoneDetail, setSelectedZoneDetail] = useState<any>(null);
  const [teamPerformance, setTeamPerformance] = useState<any[]>(cached?.data.teamPerformance ?? []);
  const [monthlyHighlights, setMonthlyHighlights] = useState<any>(cached?.data.monthlyHighlights ?? { periodLabel: "", zones: [], teams: [], bestSeller: null, bestTechnician: null });
  const fetchStats = useCallback(async (silent = false) => {
    if (!silent) setLoading(true);
    try {
      let dashboardKpis: Record<string, number> | null = null;
      const { data: kpiData, error: kpiError } = await (supabase as any).rpc("crm_dashboard_kpis");
      if (kpiError) console.warn("RPC crm_dashboard_kpis indisponible, repli sur les calculs paginés", kpiError);
      else if (kpiData && typeof kpiData === "object") dashboardKpis = kpiData as Record<string, number>;
      const [
        clientsRes,
        independentCustomersRes,
        independentProformasRes,
        independentServiceItemsRes,
        acquisitionsRes,
        plantationsRes,
        paymentsRes,
        leadsRes,
        prospectsRes,
        docsRes,
        proprietairesRes,
        parcellesRes,
        conventionsRes,
        lotsRes,
        beneficiariesRes,
        interventionsRes,
        visitReportsRes,
        technicalTicketsRes,
        commissionsRes,
        portfoliosRes,
        regionsRes,
        monnaieRes,
        directoryRes,
        teamsRes,
        teamMembersRes,
        departementsRes,
        sousPrefecturesRes,
        districtsRes,
        zoneAssignmentsRes
      ] = await runDashboardTasks([
        canClients || canTechnical || canPlantations || canCommercialTeamPerformance || canDashboardExecutiveFinance
          ? () => fetchAllDashboardPages((supabase as any).from("clients").select("id,id_unique,nom_complet,created_at,updated_at,statut,statut_global,validation_statut,validation_at,validation_demande_at,contrat_solde_at,contrat_debut_at,contrat_fin_at,prochaine_echeance,jours_retard,duree_paiement_mois,echeancier,nombre_plantations,total_hectares,superficie_ha,region_id,departement_id,district_id,sous_prefecture_id,localite,domicile,montant_total_contrat,formule_nom,formule_code,phase_actuelle,compte_actif,numero_ordre_global,commercial_id,created_by,paiement_initial_paye_at,pi_paye_at,type_client,type_client_foncier,parcelle_id,is_internal,famille_offre,mensualite_montant"))
          : () => Promise.resolve({ data: [], count: 0 }),
        canViewIndependentServiceCustomers
          ? () => fetchAllDashboardPages((supabase as any).from("independent_service_customers").select("id").is("archived_at", null))
          : () => Promise.resolve({ data: [] }),
        canViewIndependentServiceProformas
          ? () => fetchAllDashboardPages((supabase as any).from("independent_service_proformas").select("id,status,total_amount").is("archived_at", null))
          : () => Promise.resolve({ data: [] }),
        canViewIndependentServiceItems
          ? () => fetchAllDashboardPages((supabase as any).from("independent_service_items").select("proforma_id,hectares"))
          : () => Promise.resolve({ data: [] }),
        canClients || canPlantations || canDashboardExecutiveFinance || canCommercialTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("acquisitions").select("id,client_id,statut,statut_technique,validation_statut,superficie_ha,parcelle_id,created_at,created_by,duree_paiement_mois,mensualite_montant,montant_total_contrat,echeancier,formule_code,offre_code,offre_nom,famille_offre,necessite_foncier_client"))
          : () => Promise.resolve({ data: [] }),
        canPlantations || canTechnical || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("plantations").select("id,id_unique,client_id,parcelle_id,lot_id,role_attribution,acquisition_id,superficie_ha,superficie_activee,surface_reellement_plantee,date_plantation,date_activation,statut_global,created_at,region_id,departement_id,sous_prefecture_id,localite,village_nom,village,alerte_non_paiement,alerte_visite_retard,nombre_plants_prevus,nombre_plants_mis_en_terre,taux_reussite,localisation_gps_lat,localisation_gps_lng,prochaine_visite"))
          : () => Promise.resolve({ data: [] }),
        canPayments || canDashboardExecutiveFinance
          ? () => fetchAllDashboardPages((supabase as any).from("paiements").select("id,client_id,plantation_id,montant,montant_paye,statut,date_paiement,date_echeance,type_paiement,mode_paiement,reference,est_paiement_initial,created_at").order("date_paiement", { ascending: false, nullsFirst: false }).order("created_at", { ascending: false }))
          : () => Promise.resolve({ data: [] }),
        canLeads
          ? () => fetchAllDashboardPages((supabase as any).from("leads").select("id,statut,created_at,converti_at,prochaine_relance_at,assigned_to,type_lead,etape_pipeline,etape_conversion"))
          : () => Promise.resolve({ data: [] }),
        canLeads
          ? () => fetchAllDashboardPages((supabase as any).from("prospects").select("id,lead_id,statut,created_at,prochaine_relance_at,assigned_to,type_lead"))
          : () => Promise.resolve({ data: [] }),
        canClients
          ? () => fetchAllDashboardPages((supabase as any).from("documents_acquisition").select("id,client_id,statut,obligatoire,created_at"))
          : () => Promise.resolve({ data: [] }),
        canOwners || canPlantations || canClients
          ? () => fetchAllDashboardPages((supabase as any).from("proprietaires_terres").select("id,surface_totale_ha,statut,validation_statut"))
          : () => Promise.resolve({ data: [] }),
        canParcelles || canPlantations || canClients || canTechnical || canOwners
          ? () => fetchAllDashboardPages((supabase as any).from("parcelles").select("id,proprietaire_id,surface_totale_ha,surface_proprietaire_ha,surface_disponible_ha,surface_attribuee_ha,surface_agricapital_ha,plantation_partagee_activee,convention_id,statut,district_id,region_id,departement_id,sous_prefecture_id,village_id,village,created_at,archived_at"))
          : () => Promise.resolve({ data: [] }),
        canOwners || canParcelles || canPlantations
          ? () => fetchAllDashboardPages((supabase as any).from("conventions_foncieres").select("id,parcelle_id,proprietaire_id,statut,surface_totale_ha,part_proprietaire_ha,part_agricapital_ha"))
          : () => Promise.resolve({ data: [] }),
        canOwners || canParcelles || canPlantations
          ? () => fetchAllDashboardPages((supabase as any).from("lots_hectares").select("id,parcelle_id,convention_id,client_id,surface_ha,surface_attribuee_ha,statut,part_type"))
          : () => Promise.resolve({ data: [] }),
        canPlantations || canClients
          ? () => fetchAllDashboardPages((supabase as any).from("beneficiaire_attributions").select("id,client_id,statut,surface_attribuee_ha"))
          : () => Promise.resolve({ data: [] }),
        canTechnical || canPlantations || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("interventions_techniques").select("id,type_intervention,statut,date_intervention,created_at,plantation_id,client_id,parcelle_id,agent_technique_id,surface_reellement_plantee_ha"))
          : () => Promise.resolve({ data: [] }),
        canTechnical
          ? () => fetchAllDashboardPages((supabase as any).from("rapports_visites_techniques").select("id,plantation_id,client_id,date_visite,statut,prochaine_intervention"))
          : () => Promise.resolve({ data: [] }),
        canTickets || canTechnical
          ? () => fetchAllDashboardPages((supabase as any).from("tickets_techniques").select("id,plantation_id,client_id,statut,priorite,created_at,date_resolution,assigne_a"))
          : () => Promise.resolve({ data: [] }),
        canCommissions || canFinance
          ? () => fetchAllDashboardPages((supabase as any).from("commissions").select("montant_commission,statut"))
          : () => Promise.resolve({ data: [] }),
        canPortfolios || canFinance
          ? () => fetchAllDashboardPages((supabase as any).from("portefeuilles").select("solde_commissions,total_gagne,total_verse"))
          : () => Promise.resolve({ data: [] }),
        canPlantations || canClients || canOwners || canTechnical || canCommercialTeamPerformance || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("regions").select("id,nom,est_active,district_id"))
          : () => Promise.resolve({ data: [] }),
        canClients || canPayments
          ? () => fetchAllDashboardPages((supabase as any).from("v_monnaie_clients").select("client_id,monnaie_client"))
          : () => Promise.resolve({ data: [] }),
        canCommercialTeamPerformance || canTechnicalTeamPerformance || canClients || canTechnical || canPlantations || canDashboardExecutiveFinance
          ? () => fetchAllDashboardPages((supabase as any).from("profiles").select("id,user_id,nom_complet,username,poste,departement,district_id,equipe_id,region_id,ville"))
          : () => Promise.resolve({ data: [] }),
        canCommercialTeamPerformance || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("equipes").select("id,nom,type_equipe,responsable_id,superviseur_id,region_id"))
          : () => Promise.resolve({ data: [] }),
        canCommercialTeamPerformance || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("equipe_membres").select("equipe_id,profile_id"))
          : () => Promise.resolve({ data: [] }),
        canPlantations || canClients || canCommercialTeamPerformance || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("departements").select("id,nom,region_id"))
          : () => Promise.resolve({ data: [] }),
        canPlantations || canClients || canCommercialTeamPerformance || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("sous_prefectures").select("id,nom,departement_id"))
          : () => Promise.resolve({ data: [] }),
        canPlantations || canClients || canCommercialTeamPerformance || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("districts").select("id,nom,est_actif"))
          : () => Promise.resolve({ data: [] }),
        canCommercialTeamPerformance || canTechnicalTeamPerformance
          ? () => fetchAllDashboardPages((supabase as any).from("zone_assignments").select("user_id,zone_type,zone_id,created_at"))
          : () => Promise.resolve({ data: [] })
      ]);

      const clients = clientsRes.data || [];
      const independentCustomers = independentCustomersRes.data || [];
      const independentProformas = independentProformasRes.data || [];
      const independentServiceItems = independentServiceItemsRes.data || [];
      const acceptedIndependentProformas = independentProformas.filter((p: any) => ["acceptee", "en_cours", "terminee"].includes(String(p.status || "").toLowerCase()));
      const acceptedIndependentProformaIds = new Set(acceptedIndependentProformas.map((p: any) => p.id));
      const independentServiceAreaHa = independentServiceItems.reduce((sum: number, item: any) => sum + (acceptedIndependentProformaIds.has(item.proforma_id) ? Math.max(0, Number(item.hectares || 0)) : 0), 0);
      const independentServicePipelineAmount = acceptedIndependentProformas.reduce((sum: number, p: any) => sum + Math.max(0, Number(p.total_amount || 0)), 0);
      const acquisitionsForValidation = clients;
      const acquisitions = acquisitionsRes.data || [];
      const teamRows = teamsRes.data || [];
      const teamNameById = new Map(teamRows.map((team: any) => [team.id, String(team.nom || "").trim()]));
      const activeAcquisitionStatuses = new Set(["active", "en_attente_activation", "en_attente_intervention", "en_attente_paiement", "en_cours", "valide", "souscrite"]);
      const activeAcquisitionAreaByClient = new Map<string, number>();
      acquisitions.filter((a: any) => activeAcquisitionStatuses.has(String(a.statut || "").toLowerCase()) || activeAcquisitionStatuses.has(String(a.statut_technique || "").toLowerCase())).forEach((a: any) => {
        if (!a.client_id) return;
        activeAcquisitionAreaByClient.set(a.client_id, (activeAcquisitionAreaByClient.get(a.client_id) || 0) + Math.max(0, Number(a.superficie_ha || 0)));
      });
      const clientsWithAcquisitions = new Set(acquisitions
        .filter((a: any) => activeAcquisitionStatuses.has(String(a.statut || "").toLowerCase()) || activeAcquisitionStatuses.has(String(a.statut_technique || "").toLowerCase()))
        .map((a: any) => a.client_id)
        .filter(Boolean));
      const allExternalClients = clients.filter((c: any) =>
        !c.is_internal && !isAgriCapitalInternal(c) &&
        String(c.type_client || "").toLowerCase() !== "proprietaire_foncier"
      );
      // Les bénéficiaires particuliers restent hors du périmètre des clients officiels,
      // même s'ils possèdent une attribution ou une acquisition pour une plantation distincte.
      const commercialClients = allExternalClients.filter((c: any) =>
        !["beneficiaire_particulier", "associe", "associe_actionnaire", "partenaire"].includes(String(c.type_client || "").toLowerCase()) &&
        /^AC_C/i.test(String(c.id_unique || "").trim())
      );
      const plantations = plantationsRes.data || [];
      const payments = paymentsRes.data || [];
      const leads = leadsRes.data || [];
      const prospects = prospectsRes.data || [];
      const docs = docsRes.data || [];
      const proprietaires = proprietairesRes.data || [];
      const parcelles = parcellesRes.data || [];
      const conventions = conventionsRes.data || [];
      const lots = lotsRes.data || [];
      const beneficiaries = beneficiariesRes.data || [];
      const interventions = interventionsRes.data || [];
      const visitReports = visitReportsRes.data || [];
      const technicalTickets = technicalTicketsRes.data || [];
      const commissions = commissionsRes.data || [];
      const portfolios = portfoliosRes.data || [];
      const regions = (regionsRes.data || []) as MonthlyGeoRecord[];
      const departements = (departementsRes.data || []) as MonthlyGeoRecord[];
      const sousPrefectures = (sousPrefecturesRes.data || []) as MonthlyGeoRecord[];
      const districts = (districtsRes.data || []) as MonthlyGeoRecord[];
      const zoneAssignments = (zoneAssignmentsRes.data || []) as MonthlyZoneAssignment[];
      const monnaieRows = monnaieRes.data || [];
      const directory = directoryRes.data || [];
      // Une parcelle ne peut pas compter plus de surface plantée que sa surface totale,
      // même si des lignes d'attribution (bénéficiaire/propriétaire) se chevauchent.
      const sumPlantedArea = (rows: any[]) => {
        const byParcel = new Map<string, number>();
        let withoutParcel = 0;
        rows.forEach((row: any) => {
          const amount = Math.max(0, Number(row.surface_reellement_plantee ?? row.superficie_activee ?? 0));
          if (row.parcelle_id) byParcel.set(row.parcelle_id, (byParcel.get(row.parcelle_id) || 0) + amount);
          else withoutParcel += amount;
        });
        const parcelAreaById = new Map<string, number>(parcelles.map((parcel: any) => [String(parcel.id), Math.max(0, Number(parcel.surface_totale_ha || 0))] as [string, number]));
        return withoutParcel + Array.from(byParcel.entries()).reduce((sum, [id, area]) => {
          const parcelArea = parcelAreaById.get(id);
          return sum + (parcelArea == null || parcelArea <= 0 ? area : Math.min(area, parcelArea));
        }, 0);
      };

      const validPayments = payments.filter((p: any) => p.statut === "valide" && Number(p.montant_paye ?? p.montant ?? 0) > 0);
      const commercialValidPayments = validPayments.filter((p: any) => commercialClients.some((client: any) => client.id === p.client_id));
      const collected = commercialValidPayments.reduce((s: number, p: any) => s + Number(p.montant_paye ?? p.montant ?? 0), 0);
      const nowForFinance = new Date();
      const currentMonth = String(nowForFinance.getFullYear()) + "-" + String(nowForFinance.getMonth()+1).padStart(2,"0");
      const monthlyCollected = commercialValidPayments
        .filter((p: any) =>
          String(p.date_paiement || p.created_at || "").slice(0, 7) === currentMonth &&
          String(p.type_paiement || "").toUpperCase() === "MENSUALITE" &&
          p.est_paiement_initial !== true
        )
        .reduce((sum: number, p: any) => sum + Number(p.montant_paye ?? p.montant ?? 0), 0);
      // Chaque acquisition ouvre son propre cycle : J+30 pour la première
      // échéance, puis une échéance par mois, au tarif contractuel de cette acquisition.
      const monthStart = new Date(nowForFinance.getFullYear(), nowForFinance.getMonth(), 1);
      const monthlyForecast = calculateMonthlyInstallmentForecast({
        clients: commercialClients,
        acquisitions,
        month: monthStart,
      });
      const overdue = payments.filter((p: any) => {
        if (!commercialClients.some((client: any) => client.id === p.client_id)) return false;
        if (p.statut === "valide" || p.statut === "annule" || p.statut === "planifie") return false;
        if (!p.date_echeance) return false;
        return new Date(p.date_echeance) <= today() && Number(p.montant_paye || 0) < Number(p.montant || 0);
      });
      const overdueAmount = overdue.reduce((s: number, p: any) => s + Math.max(0, Number(p.montant || 0) - Number(p.montant_paye || 0)), 0);

      const dashboardClientIds = new Set(commercialClients.map((c: any) => c.id));
      const externalClientIds = new Set(allExternalClients.map((c: any) => c.id));
      const engagedHa = commercialClients.reduce((s: number, c: any) => s + Math.max(0, Number(c.total_hectares || 0)), 0);
      // Les indicateurs techniques couvrent aussi les plantations des bénéficiaires AC_B,
      // sans les réintégrer aux statistiques commerciales.
      const scopedPlantations = plantations.filter((p: any) => p.client_id && externalClientIds.has(p.client_id));
      let plantedHa = scopedPlantations.reduce((s: number, p: any) =>
        s + Number(p.surface_reellement_plantee ?? p.superficie_activee ?? 0), 0);
      let remainingHa = Math.max(0, engagedHa - plantedHa);
      const productionRows = plantations.filter((p: any) => p.statut_global === "en_production");
      const productionHa = sumPlantedArea(productionRows);
      const pipelineLeads = leads.filter((l: any) => (l.etape_pipeline || "lead") === "lead");
      const prospectLeadIds = new Set(prospects.map((p: any) => p.lead_id).filter(Boolean));
      const legacyProspectRows = leads.filter((l: any) => l.etape_pipeline === "prospect" && !prospectLeadIds.has(l.id));
      const pipelineProspects = [...prospects, ...legacyProspectRows];
      const convertedRows = leads.filter((l: any) => l.etape_pipeline === "converti" || l.statut === "converti" || Boolean(l.converti_at));
      const convertedLeads = convertedRows.filter((l: any) => l.etape_conversion !== "prospect").length;
      const convertedProspects = prospects.filter((p: any) => p.statut === "converti").length + convertedRows.filter((l: any) => l.etape_conversion === "prospect" && !prospectLeadIds.has(l.id)).length;
      const newLeads = pipelineLeads.filter((l: any) => l.statut === "nouveau").length;
      const followupLeads = [...pipelineLeads, ...pipelineProspects].filter((row: any) =>
        row.prochaine_relance_at && new Date(row.prochaine_relance_at) <= new Date()
      ).length;
      const conversionRate = pipelineLeads.length + convertedLeads
        ? Math.round((convertedLeads / (pipelineLeads.length + convertedLeads)) * 100) : 0;
      const prospectsConversionRate = pipelineProspects.length
        ? Math.round((convertedProspects / pipelineProspects.length) * 100) : 0;
      // Le tableau de bord foncier prend les conventions actives comme référence contractuelle.
      // Les parcelles sans convention active et les propriétaires non validés sont exclus.
      const activeConventions = conventions.filter((c: any) => String(c.statut || "").trim().toLowerCase() === "active");
      const activeConventionByParcel = new Map<string, any>();
      const activeConventionById = new Map<string, any>();
      activeConventions.forEach((c: any) => {
        activeConventionById.set(c.id, c);
        if (c.parcelle_id) activeConventionByParcel.set(c.parcelle_id, c);
      });
      const conventionForParcel = (p: any) => activeConventionByParcel.get(p.id) || activeConventionById.get(p.convention_id);
      const validatedOwnerIds = new Set(proprietaires
        .filter((owner: any) => ["valide", "validee", "validé", "validée", "actif", "active"].includes(String(owner.validation_statut || owner.statut || "").toLowerCase()))
        .map((owner: any) => owner.id));
      const validatedPartnershipParcels = parcelles.filter((p: any) =>
        Boolean(p.proprietaire_id) && validatedOwnerIds.has(p.proprietaire_id) &&
        Boolean(conventionForParcel(p)) &&
        !["archive", "annulee", "annulée"].includes(String(p.statut || "").toLowerCase())
      );
      const validatedPartnershipParcelIds = new Set(validatedPartnershipParcels.map((p: any) => p.id));
      const ownerAreaHa = proprietaires.reduce((sum: number, owner: any) => sum + Number(owner.surface_totale_ha || 0), 0);
      const plantedByPartnershipParcel = new Map<string, number>();
      plantations.filter((p: any) => p.parcelle_id && validatedPartnershipParcelIds.has(p.parcelle_id)).forEach((p: any) => {
        const amount = Math.max(0, Number(p.surface_reellement_plantee ?? p.superficie_activee ?? 0));
        plantedByPartnershipParcel.set(p.parcelle_id, (plantedByPartnershipParcel.get(p.parcelle_id) || 0) + amount);
      });
      const agriAllocatedByParcel = new Map<string, number>();
      const lotById = new Map<string, any>(lots.map((lot: any) => [String(lot.id), lot] as [string, any]));
      lots.filter((lot: any) => String(lot.part_type || "").toLowerCase() === "agricapital").forEach((lot: any) => {
        if (!lot.parcelle_id) return;
        const allocated = Math.max(
          Number(lot.surface_attribuee_ha || 0),
          String(lot.statut || "").toLowerCase() === "attribue" ? Number(lot.surface_ha || 0) : 0
        );
        agriAllocatedByParcel.set(lot.parcelle_id, (agriAllocatedByParcel.get(lot.parcelle_id) || 0) + Math.max(0, allocated));
      });
      const agriPlantedByParcel = new Map<string, number>();
      const ownerPlantedByParcel = new Map<string, number>();
      plantations.forEach((plantation: any) => {
        if (!plantation.parcelle_id) return;
        const lot = plantation.lot_id ? lotById.get(String(plantation.lot_id)) : null;
        const plantedArea = Math.max(0, Number(plantation.surface_reellement_plantee ?? plantation.superficie_activee ?? plantation.superficie_ha ?? 0));
        const lotArea = lot ? Math.max(0, Number(lot.surface_ha || 0)) : plantedArea;
        const area = Math.min(plantedArea, lotArea);
        const partType = String(lot?.part_type || "").toLowerCase();
        if (partType === "agricapital") {
          agriPlantedByParcel.set(plantation.parcelle_id, (agriPlantedByParcel.get(plantation.parcelle_id) || 0) + area);
        } else if (partType === "proprietaire" || (!lot && String(plantation.role_attribution || "").toLowerCase() === "proprietaire")) {
          ownerPlantedByParcel.set(plantation.parcelle_id, (ownerPlantedByParcel.get(plantation.parcelle_id) || 0) + area);
        }
      });
      const partnershipMetrics = validatedPartnershipParcels.reduce((acc: any, p: any) => {
        const convention = conventionForParcel(p);
        const total = Math.max(0, Number(convention?.surface_totale_ha ?? p.surface_totale_ha ?? 0));
        const physicalParcelArea = Math.max(0, Number(p.surface_totale_ha || 0));
        const agriShare = Math.min(total, Math.max(0, Number(convention?.part_agricapital_ha ?? p.surface_agricapital_ha ?? 0)));
        const ownerShare = Math.min(Math.max(0, total - agriShare), Math.max(0, Number(convention?.part_proprietaire_ha ?? p.surface_proprietaire_ha ?? (total - agriShare))));
        // Seuls les lots explicitement rattachés à la part AgriCapital sont déduits.
        const transferred = Math.min(agriShare, Math.max(0, agriAllocatedByParcel.get(p.id) || 0));
        // La plantation réelle est plafonnée à la surface physique de la parcelle.
        const planted = Math.min(total, physicalParcelArea || total, Math.max(0, plantedByPartnershipParcel.get(p.id) || 0));
        const agriPlanted = Math.min(Math.max(0, agriShare - transferred), Math.max(0, agriPlantedByParcel.get(p.id) || 0));
        const ownerPlanted = Math.min(ownerShare, Math.max(0, ownerPlantedByParcel.get(p.id) || 0));
        acc.totalArea += total;
        acc.planted += planted;
        acc.ownerArea += ownerShare;
        acc.ownerPlanted += ownerPlanted;
        acc.ownerRemaining += Math.max(0, ownerShare - ownerPlanted);
        acc.agriArea += agriShare;
        acc.agriPlanted += agriPlanted;
        acc.agriTransferred += transferred;
        // Les plantations liées à un lot AgriCapital sont déjà comprises dans les lots attribués : ne pas les déduire deux fois.
        acc.agriRemaining += Math.max(0, agriShare - transferred);
        return acc;
      }, {totalArea:0,planted:0,ownerArea:0,ownerPlanted:0,ownerRemaining:0,agriArea:0,agriPlanted:0,agriTransferred:0,agriRemaining:0});
      const partnershipPlantedHa = partnershipMetrics.planted;
      const partnershipRemainingHa = partnershipMetrics.ownerRemaining + partnershipMetrics.agriRemaining;
      const partnerOwnerAreaHa = partnershipMetrics.ownerArea;
      const partnerOwnerPlantedHa = partnershipMetrics.ownerPlanted;
      const partnerOwnerRemainingHa = partnershipMetrics.ownerRemaining;
      const agriCapitalAreaHa = partnershipMetrics.agriArea;
      const agriCapitalSoldToClientsHa = partnershipMetrics.agriTransferred;
      const foncierPlantedHa = partnershipMetrics.agriPlanted;
      const foncierRemainingHa = partnershipMetrics.agriRemaining;
      const clientParcelIds = new Set(commercialClients.filter((c: any) => c.parcelle_id).map((c: any) => c.parcelle_id).filter((id: string) => !validatedPartnershipParcelIds.has(id)));
      const clientParcelRows = parcelles.filter((p: any) => clientParcelIds.has(p.id));
      const clientParcelCount = clientParcelRows.length;
      const clientParcelAreaHa = clientParcelRows.reduce((sum: number, p: any) => sum + Number(p.surface_totale_ha || 0), 0);
      const internalClientIds = new Set(clients.filter((c: any) => c.is_internal === true).map((c: any) => c.id));
      const internalPlantationRows = plantations.filter((p: any) => internalClientIds.has(p.client_id) && (!p.parcelle_id || !validatedPartnershipParcelIds.has(p.parcelle_id)));
      const internalPlantedHa = sumPlantedArea(internalPlantationRows);
      const internalAreaHa = internalPlantationRows.reduce((sum: number, p: any) => sum + Number(p.superficie_ha || 0), 0);
      const plantationAcquisitionIds = new Set(plantations.map((p: any) => p.acquisition_id).filter(Boolean));
      const unplantedAcquisitionArea = acquisitions
        .filter((a: any) => activeAcquisitionStatuses.has(String(a.statut || "").toLowerCase()) &&
          !plantationAcquisitionIds.has(a.id) && !a.parcelle_id)
        .reduce((sum: number, a: any) => sum + Number(a.superficie_ha || 0), 0);
      const plantationsWithoutParcelArea = plantations
        .filter((p: any) => !p.parcelle_id && !internalClientIds.has(p.client_id))
        .reduce((sum: number, p: any) => sum + Number(p.superficie_ha || 0), 0);
      plantedHa = sumPlantedArea(plantations);
      const plantingTargetHa = commercialClients.filter((client: any) =>
        client.validation_statut === "valide" &&
        ["actif", "active"].includes(String(client.statut || client.statut_global || "").toLowerCase())
      ).reduce((sum: number, client: any) => {
        const hectares = Math.max(0, Number(client.total_hectares ?? client.superficie_ha ?? 0));
        const formula = `${client.formule_code || ""} ${client.famille_offre || ""} ${client.formule_nom || ""}`.toUpperCase();
        // PalmInvest engage aussi la même superficie à planter chez le propriétaire.
        return sum + hectares * (formula.includes("PALMINVEST") ? 2 : 1);
      }, 0);
      remainingHa = Math.max(0, plantingTargetHa - plantedHa);
      // Le prévisionnel mensuel est calculé à partir des échéances individuelles ci-dessus.
      const internalRemainingHa = Math.max(0, internalAreaHa - internalPlantedHa);

      // Le prévisionnel commercial dépend de la validation du contrat, pas de l'activation
      // facultative du compte portail : un client peut payer avant de créer son accès.
      const activeContracts = commercialClients.filter((c: any) =>
        c.validation_statut === "valide" &&
        ["actif", "active"].includes(String(c.statut || c.statut_global || "").toLowerCase()) &&
        Number(c.montant_total_contrat || 0) > 0
      );
      const contractRows = activeContracts.filter((c: any) => Number(c.montant_total_contrat || 0) > 0);
      const paidByClient = new Map<string, number>();
      commercialValidPayments.forEach((p: any) => paidByClient.set(p.client_id, (paidByClient.get(p.client_id) || 0) + Number(p.montant_paye ?? p.montant ?? 0)));
      const contractProgress = contractRows.map((c: any) => {
        const total = Number(c.montant_total_contrat || 0);
        const paid = paidByClient.get(c.id) || 0;
        const settled = Boolean(c.contrat_solde_at);
        return { client: c, total, paid, remaining: settled ? 0 : Math.max(0, total - paid), pct: settled ? 100 : total > 0 ? Math.min(100, Math.round((paid * 100) / total)) : 0 };
      });
      const avgProgress = contractProgress.length ? Math.round(contractProgress.reduce((s: number, r: any) => s + r.pct, 0) / contractProgress.length) : 0;
      // Un contrat soldé ne conserve que son encaissement réel dans le prévisionnel.
      // Cela évite de compter une seconde fois un solde annulé/abandonné à la clôture.
      const forecastRevenue = contractProgress.reduce((sum: number, row: any) => sum + (row.client.contrat_solde_at ? row.paid : row.total), 0);
      const dueAmount = contractProgress.reduce((s: number, r: any) => s + r.remaining, 0);
      const settledClients = contractProgress.filter((r: any) => r.total > 0 && r.remaining <= 0).length;

      const clientCredit = monnaieRows.filter((row: any) => commercialClients.some((client: any) => client.id === row.client_id)).reduce((sum: number, row: any) => sum + Math.max(0, Number(row.monnaie_client || 0)), 0);
      const contractEndDates = contractRows
        .map((r: any) => r.contrat_fin_at ? new Date(r.contrat_fin_at) : null)
        .filter((d: Date | null): d is Date => Boolean(d && d.getTime() > Date.now()));
      const avgDaysRemaining = contractEndDates.length
        ? Math.round(contractEndDates.reduce((s: number, d: Date) => s + Math.max(0, Math.ceil((d.getTime() - Date.now()) / 86400000)), 0) / contractEndDates.length)
        : null;
      const recoveryRate = dueAmount + collected > 0 ? Math.round((collected / (collected + dueAmount)) * 100) : 0;

      const commissionTotal = commissions
        .filter((c: any) => c.statut !== "annule")
        .reduce((s: number, c: any) => s + Number(c.montant_commission || 0), 0);
      const portfolioTotal = commissions.filter((c: any) => c.statut !== "annule" && c.statut !== "payee").reduce((s: number, c: any) => s + Number(c.montant_commission || 0), 0);

      setStats({
        ...(dashboardKpis || {}),
        clients: commercialClients.length,
        commercialClients: commercialClients.length,
        clientsActive: commercialClients.filter((c:any)=>(["actif","active"].includes(String(c.statut||"").toLowerCase()) || ["actif","active"].includes(String(c.statut_global||"").toLowerCase()))).length,
        clientsOverdue: commercialClients.filter((c:any)=>{
          if (c.contrat_solde_at) return false;
          const statusLate = ["en_retard","retard","impaye","impayé"].includes(String(c.statut||"").toLowerCase()) || ["en_retard","retard","impaye","impayé"].includes(String(c.statut_global||"").toLowerCase());
          const storedDays = Number(c.jours_retard || 0);
          const due = c.prochaine_echeance ? new Date(c.prochaine_echeance) : null;
          const today = new Date(); today.setHours(0,0,0,0);
          if (due && !Number.isNaN(due.getTime())) { due.setHours(0,0,0,0); return Math.max(storedDays, Math.floor((today.getTime()-due.getTime())/86400000)) > 0; }
          return statusLate || storedDays > 0;
        }).length,
        clientsSuspended: commercialClients.filter((c:any)=>["suspendu","suspendue","suspended"].includes(String(c.statut||c.statut_global||"").toLowerCase())).length,
        clientsPendingValidation: commercialClients.filter((c:any)=>["a_valider","modification_demandee"].includes(String(c.validation_statut||""))).length,
        salesPendingValidation: acquisitionsForValidation.filter((a:any)=>["a_valider","modification_demandee"].includes(String(a.validation_statut||""))).length,
        leads: pipelineLeads.length,
        prospects: pipelineProspects.length,
        leadsNew: newLeads,
        leadsConverted: convertedLeads,
        prospectsConverted: convertedProspects,
        leadsFollowup: followupLeads,
        conversionRate,
        prospectsConversionRate,
        ownerAreaHa,
        partnershipTotalHa: partnershipMetrics.totalArea,
        activePartnershipConventions: activeConventions.length,
        partnershipParcelCount: validatedPartnershipParcels.length,
        partnershipPlantedHa,
        partnershipRemainingHa,
        partnerOwnerAreaHa,
        partnerOwnerPlantedHa,
        partnerOwnerRemainingHa,
        agriCapitalAreaHa,
        agriCapitalSoldToClientsHa,
        foncierPlantedHa,
        foncierRemainingHa,
        clientParcelCount,
        clientParcelAreaHa,
        settledClients,
        internalPlantations: internalPlantationRows.length,
        internalAreaHa,
        internalPlantedHa,
        internalRemainingHa,
        plantations: plantations.length,
        plantedHa,
        engagedHa,
        remainingHa,
        production: productionRows.length,
        productionHa,
        collected,
        overdueCount: overdue.length,
        overdueAmount,
        dueAmount,
        recoveryRate,
        documentsPending: docs.filter((d: any) => d.statut === "en_attente" && commercialClients.some((client: any) => client.id === d.client_id)).length,
        proprietaires: proprietaires.length,
        ownersPendingValidation: proprietaires.filter((owner: any) => owner.validation_statut === "a_valider").length,
        parcelles: parcelles.length,
        proprietaireParcelles: parcelles.filter((p: any) => Boolean(p.proprietaire_id)).length,
        beneficiaries: allExternalClients.filter((c: any) => String(c.type_client || "").toLowerCase() === "beneficiaire_particulier").length,
        activeContracts: activeContracts.length,
        preActivationContracts: activeContracts.filter((r: any) => r.phase_actuelle === "pre_activation").length,
        installationContracts: activeContracts.filter((r: any) => ["installation", "plantation"].includes(String(r.phase_actuelle || "").toLowerCase())).length,
        productionContracts: activeContracts.filter((r: any) => r.phase_actuelle === "production").length,
        avgProgress,
        avgDaysRemaining,
        commissions: commissionTotal,
        portfolio: portfolioTotal,
        forecastRevenue,
        monthlyForecast,
        monthlyCollected,
        monthlyCollectionRate: monthlyForecast > 0 ? Math.round((monthlyCollected / monthlyForecast) * 1000) / 10 : 0,
        plantingTargetHa,
        patrimoineTotalHa: plantedHa,
        clientCredit,
        independentCustomers: independentCustomers.length,
        independentProformas: independentProformas.length,
        independentAcceptedProformas: acceptedIndependentProformas.length,
        independentServiceAreaHa,
        independentServicePipelineAmount,
      });

      // IMPORTANT: "Clients récents" = ordre de création récent, pas numéro métier.
      setRecentClients(
        [...commercialClients]
          .sort((a: any, b: any) => {
            const byDate = new Date(b.created_at || 0).getTime() - new Date(a.created_at || 0).getTime();
            return byDate || Number(b.numero_ordre_global || 0) - Number(a.numero_ordre_global || 0);
          })
          .slice(0, 5)
      );

      // IMPORTANT: uniquement les paiements réellement encaissés/validés.
      // Les échéances planifiées et les lignes à 0 F ne sont jamais affichées ici.
      const clientMap = new Map(clients.map((c: any) => [c.id, c.nom_complet]));
      setRecentPayments(
        [...validPayments]
          .filter((p: any) => p.date_paiement)
          .sort((a: any, b: any) => new Date(b.date_paiement).getTime() - new Date(a.date_paiement).getTime())
          .slice(0, 5)
          .map((p: any) => ({ ...p, client_nom: clientMap.get(p.client_id) || "—" }))
      );

      const { data: activeOfficialOffers, error: offersError } = await (supabase as any)
        .from("offres").select("code,nom,famille_offre,ordre").eq("actif", true).order("ordre", { ascending: true });
      if (offersError) console.warn("Catalogue des offres indisponible pour le classement", offersError);
      const offerRows = (activeOfficialOffers || [
        { code: "palm-invest", nom: "PalmInvest", famille_offre: "PALMINVEST", ordre: 1 },
        { code: "terra-palm", nom: "TerraPalm", famille_offre: "TERRAPALM", ordre: 2 },
        { code: "PALMTERROIR", nom: "PalmTerroir", famille_offre: "PALMTERROIR", ordre: 3 },
      ]) as any[];
      const officialOffers = new Map<string, any>(offerRows.map((offer: any) => [
        String(offer.famille_offre || offer.code || "").toUpperCase(),
        { name: offer.nom, code: offer.code, clients: 0, hectares: 0, ordre: Number(offer.ordre || 9999) },
      ]));
      const commercialClientIdsForOffers = new Set(commercialClients.map((client: any) => String(client.id)));
      const excludedSaleStatuses = new Set(["annule", "annulee", "cancelled", "canceled", "refuse", "refusee", "supprime", "supprimee"]);
      acquisitions.filter((acquisition: any) =>
        commercialClientIdsForOffers.has(String(acquisition.client_id || "")) &&
        !excludedSaleStatuses.has(String(acquisition.statut || "").normalize("NFD").replace(/[\\u0300-\\u036f]/g, "").toLowerCase()) &&
        !excludedSaleStatuses.has(String(acquisition.statut_technique || "").normalize("NFD").replace(/[\\u0300-\\u036f]/g, "").toLowerCase())
      ).forEach((acquisition: any) => {
        const family = String(acquisition.famille_offre || "").toUpperCase();
        const code = String(acquisition.offre_code || "").toUpperCase();
        let officialFamily = officialOffers.has(family) ? family : [...officialOffers.keys()].find(key => code === key || code === String(officialOffers.get(key)?.code || "").toUpperCase());
        // Une offre personnalisée rejoint le catalogue selon sa nature foncière, jamais selon sa formule.
        if (!officialFamily && (family === "PERSONNALISEE" || code.includes("PERSONNALISEE"))) {
          const isPalmTerroirPersonalization = code === "EMMANUEL_PERSONNALISEE_20261024" || /terroir/i.test(String(acquisition.offre_nom || ""));
          officialFamily = isPalmTerroirPersonalization ? "PALMTERROIR" : acquisition.necessite_foncier_client ? "TERRAPALM" : "PALMINVEST";
        }
        if (!officialFamily && code.includes("TERROIR")) officialFamily = "PALMTERROIR";
        if (!officialFamily) return;
        const row = officialOffers.get(officialFamily);
        if (!row) return;
        row.clients += 1;
        row.hectares += Math.max(0, Number(acquisition.superficie_ha || 0));
      });
      setOfferPerformance([...officialOffers.values()].sort((a, b) => b.hectares - a.hectares || b.clients - a.clients || a.ordre - b.ordre));

      if (canCommercialTeamPerformance || canTechnicalTeamPerformance) {
        const profileByUser = new Map(directory.map((p: any) => [p.user_id, p]));
        const profileById = new Map(directory.map((p: any) => [p.id, p]));
        const memberRows = (teamMembersRes.data || []) as any[];
        const teamsByMember = new Map<string, Set<string>>();
        const memberIdsByTeam = new Map<string, Set<string>>();
        const teamTypeById = new Map<string, string>(teamRows.map((team: any) => [String(team.id), String(team.type_equipe || "").toLowerCase()]));
        memberRows.forEach((member: any) => {
          if (!member.equipe_id || !member.profile_id) return;
          const profile = (profileById.get(member.profile_id) || profileByUser.get(member.profile_id)) as any;
          const keys = new Set([String(member.profile_id), String(profile?.id || ""), String(profile?.user_id || "")].filter(Boolean));
          const memberSet = memberIdsByTeam.get(String(member.equipe_id)) || new Set<string>();
          memberSet.add(String(member.profile_id));
          memberIdsByTeam.set(String(member.equipe_id), memberSet);
          keys.forEach((id) => {
            if (!teamsByMember.has(id)) teamsByMember.set(id, new Set<string>());
            teamsByMember.get(id)!.add(String(member.equipe_id));
          });
        });
        // Le rattachement direct profiles.equipe_id est également une source officielle
        // utilisée par v_performance_equipes ; ne pas dépendre uniquement de equipe_membres.
        directory.forEach((profile: any) => {
          const teamId = String(profile.equipe_id || "");
          const profileId = String(profile.id || "");
          if (!teamId || !profileId || !teamTypeById.has(teamId)) return;
          const memberSet = memberIdsByTeam.get(teamId) || new Set<string>();
          memberSet.add(profileId);
          memberIdsByTeam.set(teamId, memberSet);
          [profileId, String(profile.user_id || "")].filter(Boolean).forEach((id) => {
            const teamIds = teamsByMember.get(id) || new Set<string>();
            teamIds.add(teamId);
            teamsByMember.set(id, teamIds);
          });
        });
        const membersByTeam = new Map<string, number>([...memberIdsByTeam.entries()].map(([teamId, ids]) => [teamId, ids.size]));
        const teamMap = new Map<string, any>();
        const assignedClientIdsByTeam = new Map<string, Set<string>>();
        if (canCommercialTeamPerformance) commercialClients.forEach((cl: any) => {
          // Un dossier commercial n'est attribué qu'aux équipes commerciales, jamais aux équipes techniques.
          const responsibleId = cl.commercial_id || cl.created_by;
          const profile = (profileByUser.get(responsibleId) || profileById.get(responsibleId)) as any;
          const teamIds = teamsByMember.get(String(responsibleId || "")) || teamsByMember.get(String(profile?.id || "")) || teamsByMember.get(String(profile?.user_id || "")) || new Set<string>();
          teamIds.forEach((teamId) => {
            if (teamTypeById.get(teamId) !== "commercial") return;
            const key="commercial:"+teamId;
            const row=teamMap.get(key)||{key,teamId,type:"commercial",nom:teamNameById.get(teamId)||"Équipe commerciale",clients:0,hectares:0,interventions:0,members:membersByTeam.get(teamId)||0};
            const assigned = assignedClientIdsByTeam.get(teamId) || new Set<string>();
            if (!assigned.has(String(cl.id))) {
              assigned.add(String(cl.id));
              row.clients += 1;
              // Priorité aux hectares des acquisitions actives; repli sur la superficie client enregistrée.
              row.hectares += activeAcquisitionAreaByClient.get(cl.id) || Math.max(0, Number(cl.total_hectares || 0));
            }
            assignedClientIdsByTeam.set(teamId, assigned);
            teamMap.set(key,row);
          });
        });
        if (canTechnicalTeamPerformance) interventions.forEach((i: any) => {
          const profile = (profileById.get(i.agent_technique_id) || profileByUser.get(i.agent_technique_id)) as any;
          const teamIds = teamsByMember.get(String(i.agent_technique_id)) || teamsByMember.get(String(profile?.id || "")) || teamsByMember.get(String(profile?.user_id || "")) || new Set<string>();
          teamIds.forEach((teamId) => {
            if (teamTypeById.get(teamId) !== "technique") return;
            const key="technique:"+teamId;
            const row=teamMap.get(key)||{key,teamId,type:"technique",nom:teamNameById.get(teamId)||"Équipe technique",clients:0,hectares:0,interventions:0,members:membersByTeam.get(teamId)||0};
            row.interventions+=1;
            teamMap.set(key,row);
          });
        });
        setTeamPerformance([...teamMap.values()].sort((a,b)=>(b.clients+b.interventions)-(a.clients+a.interventions)).slice(0,10));

        // Classement fondé sur les ventes enregistrées et les interventions réalisées.
        // En l'absence d'activité dans le mois courant, le dernier mois actif est affiché.
        const clientsById = new Map<string, MonthlyGeoRecord>(clients.map((client: MonthlyGeoRecord) => [String(client.id), client] as [string, MonthlyGeoRecord]));
        const plantationsById = new Map<string, MonthlyGeoRecord>(plantations.map((plantation: MonthlyGeoRecord) => [String(plantation.id), plantation] as [string, MonthlyGeoRecord]));
        const parcellesById = new Map<string, MonthlyGeoRecord>(parcelles.map((parcel: MonthlyGeoRecord) => [String(parcel.id), parcel] as [string, MonthlyGeoRecord]));
        const sousPrefectureById = new Map<string, MonthlyGeoRecord>(sousPrefectures.map((item: MonthlyGeoRecord) => [String(item.id), item] as [string, MonthlyGeoRecord]));
        const departmentById = new Map<string, MonthlyGeoRecord>(departements.map((item: MonthlyGeoRecord) => [String(item.id), item] as [string, MonthlyGeoRecord]));
        const districtById = new Map<string, MonthlyGeoRecord>(districts.map((item: MonthlyGeoRecord) => [String(item.id), item] as [string, MonthlyGeoRecord]));
        const zoneAssignmentsByUser = new Map<string, MonthlyZoneAssignment[]>();
        [...zoneAssignments].sort((a: MonthlyZoneAssignment, b: MonthlyZoneAssignment) => new Date(b.created_at || 0).getTime() - new Date(a.created_at || 0).getTime()).forEach((item: MonthlyZoneAssignment) => {
          const userId = String(item.user_id || "");
          if (!userId) return;
          const assignments = zoneAssignmentsByUser.get(userId) || [];
          assignments.push(item);
          zoneAssignmentsByUser.set(userId, assignments);
        });
        const ignoredStatuses = new Set(["annule", "annulee", "cancelled", "canceled", "refuse", "refusee", "supprime", "supprimee"]);
        const normalizeStatus = (value: unknown) => String(value || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
        // Une vente CRM est portée par le dossier client officiel validé.
        // La date de classement est la date de validation, pas la date de création
        // d'une ligne d'acquisition secondaire (qui peut être absente ou antérieure).
        const saleEvents = commercialClients.filter((item: any) => {
          const status = normalizeStatus(item.statut || item.statut_global);
          const validationStatus = normalizeStatus(item.validation_statut);
          const validated = validationStatus === "valide" || Boolean(item.validation_at && ["actif", "active"].includes(status));
          return validated && !ignoredStatuses.has(status) &&
            !ignoredStatuses.has(normalizeStatus(item.statut_technique)) &&
            Boolean(item.validation_at || item.created_at);
        });
        const doneInterventions = interventions.filter((item: any) =>
          item.date_intervention && ["realisee", "terminee", "effectuee", "validee"].includes(normalizeStatus(item.statut))
        );
        // Le classement suit toujours le mois civil courant, même sans activité : aucun report au mois précédent.
        const rankingMonth = currentMonth;
        const periodLabel = new Date(rankingMonth + "-01T12:00:00").toLocaleDateString("fr-FR", { month: "long", year: "numeric" });
        const monthSales = saleEvents.filter((item: any) => String(item.validation_at || item.created_at).slice(0, 7) === rankingMonth);
        const monthInterventions = doneInterventions.filter((item: any) => String(item.date_intervention).slice(0, 7) === rankingMonth);

        const monthlyTeamScores = new Map<string, MonthlyTeamScore>();
        const addTeamActivity = (actorId: string, kind: "sale" | "intervention", hectares = 0) => {
          if (!actorId) return;
          const profile = profileByUser.get(actorId) || profileById.get(actorId);
          const keys = new Set([actorId, String((profile as any)?.id || ""), String((profile as any)?.user_id || "")].filter(Boolean));
          const teamIds = new Set<string>();
          keys.forEach((key) => (teamsByMember.get(key) || new Set<string>()).forEach((id) => teamIds.add(id)));
          teamIds.forEach((teamId) => {
            const rawType = normalizeGeoName(teamTypeById.get(teamId) || "");
            if (kind === "sale" && !rawType.includes("commercial")) return;
            if (kind === "intervention" && !rawType.includes("technique")) return;
            const rawTeamName = String(teamNameById.get(teamId) || "");
            const teamAreaName = rawTeamName.replace(/_[CT]\d+$/i, "").replace(/[_-]+/g, " ").trim();
            const teamTypeLabel = rawType.includes("commercial") ? "équipe commerciale" : rawType.includes("technique") ? "équipe technique" : rawType ? "équipe " + rawType : "équipe";
            const row = monthlyTeamScores.get(teamId) || {
              id: teamId,
              nom: teamAreaName ? teamAreaName + " — " + teamTypeLabel : teamTypeLabel,
              type: rawType || "equipe",
              score: 0,
              sales: 0,
              salesHa: 0,
              interventions: 0,
              interventionsHa: 0,
            };
            row.score += 1;
            if (kind === "sale") { row.sales += 1; row.salesHa += Math.max(0, hectares); }
            else { row.interventions += 1; row.interventionsHa += Math.max(0, hectares); }
            monthlyTeamScores.set(teamId, row);
          });
        };
        const personScores = { sale: new Map<string, number>(), intervention: new Map<string, number>() };
        const personAreas = { sale: new Map<string, number>(), intervention: new Map<string, number>() };
        const addPerson = (actorId: string, kind: "sale" | "intervention", hectares = 0) => {
          if (!actorId) return;
          const profile: any = profileByUser.get(actorId) || profileById.get(actorId);
          const key = String(profile?.id || actorId);
          personScores[kind].set(key, (personScores[kind].get(key) || 0) + 1);
          personAreas[kind].set(key, (personAreas[kind].get(key) || 0) + Math.max(0, hectares));
        };
        monthSales.forEach((item: any) => {
          const actorId = String(item.commercial_id || item.created_by || "");
          const hectares = Number(item.total_hectares ?? item.superficie_ha ?? 0);
          addTeamActivity(actorId, "sale", hectares);
          addPerson(actorId, "sale", hectares);
        });
        monthInterventions.forEach((item: any) => { const plantation = plantationsById.get(String(item.plantation_id || "")); addTeamActivity(String(item.agent_technique_id || ""), "intervention", Number(plantation?.superficie_ha || 0)); addPerson(String(item.agent_technique_id || ""), "intervention", Number(plantation?.superficie_ha || 0)); });
        const pickBest = (map: Map<string, number>, areas: Map<string, number>) => {
          const ranked = [...map.entries()].map(([id, score]) => {
            const profile: any = profileById.get(id) || profileByUser.get(id);
            return { id, score, hectares: areas.get(id) || 0, nom: String(profile?.nom_complet || profile?.username || "").trim() };
          }).filter((item) => item.nom && item.score > 0).sort((a, b) => b.score - a.score || a.nom.localeCompare(b.nom, "fr"));
          return ranked[0] || null;
        };
        const bestSeller = pickBest(personScores.sale, personAreas.sale);
        const bestTechnician = pickBest(personScores.intervention, personAreas.intervention);

        const departmentNameById = new Map<string, string>(departements.map((item: MonthlyGeoRecord) => [String(item.id), String(item.nom || "")] as [string, string]));
        const regionNameById = new Map<string, string>(regions.map((item: MonthlyGeoRecord) => [String(item.id), String(item.nom || "")] as [string, string]));
        const departmentIdByName = new Map<string, string>(departements.map((item: any) => [normalizeGeoName(item.nom), String(item.id)] as [string, string]));
        const regionIdByName = new Map<string, string>(regions.map((item: any) => [normalizeGeoName(item.nom), String(item.id)] as [string, string]));
        const zoneScores = new Map<string, MonthlyZoneScore>();
        const districtNameById = new Map<string, string>(districts.map((item: MonthlyGeoRecord) => [String(item.id), String(item.nom || "")] as [string, string]));
        const addZoneActivity = (client: MonthlyGeoRecord | null | undefined, plantation: MonthlyGeoRecord | null | undefined, parcel: MonthlyGeoRecord | null | undefined, actorId: string, activityDate: string, kind: "sale" | "intervention", hectares = 0) => {
          const clientSubPrefecture = sousPrefectureById.get(String(client?.sous_prefecture_id || ""));
          const plantationSubPrefecture = sousPrefectureById.get(String(plantation?.sous_prefecture_id || ""));
          const parcelSubPrefecture = sousPrefectureById.get(String(parcel?.sous_prefecture_id || ""));
          const actorProfile = (profileByUser.get(actorId) || profileById.get(actorId)) as MonthlyProfileLocation | undefined;
          const actorAssignments = zoneAssignmentsByUser.get(actorId) || zoneAssignmentsByUser.get(String(actorProfile?.user_id || "")) || [];
          const eventTime = new Date(activityDate).getTime();
          const assignedZone = actorAssignments.find((item: MonthlyZoneAssignment) => !item.created_at || new Date(item.created_at).getTime() <= eventTime);
          const assignedType = normalizeGeoName(assignedZone?.zone_type);
          const assignedZoneId = String(assignedZone?.zone_id || "");
          const assignedSubPrefecture = assignedType === "sous prefecture" ? sousPrefectureById.get(assignedZoneId) : null;
          const assignedDepartmentId = assignedType === "departement" || assignedType === "department" ? assignedZoneId : String(assignedSubPrefecture?.departement_id || "");
          const assignedRegionId = assignedType === "region" ? assignedZoneId : "";
          const assignedDistrictId = assignedType === "district" ? assignedZoneId : "";
          const rawDistrictId = String(client?.district_id || plantation?.district_id || parcel?.district_id || assignedDistrictId || "");
          const rawDepartmentId = String(client?.departement_id || plantation?.departement_id || parcel?.departement_id || clientSubPrefecture?.departement_id || plantationSubPrefecture?.departement_id || parcelSubPrefecture?.departement_id || assignedDepartmentId || "");
          const rawRegionId = String(client?.region_id || plantation?.region_id || parcel?.region_id || assignedRegionId || departmentById.get(rawDepartmentId)?.region_id || districtById.get(rawDistrictId)?.region_id || "");
          const locality = String(client?.localite || plantation?.localite || plantation?.village_nom || plantation?.village || parcel?.village || clientSubPrefecture?.nom || plantationSubPrefecture?.nom || parcelSubPrefecture?.nom || assignedSubPrefecture?.nom || "").trim();
          // Une localité identique au nom d'un département doit rejoindre ce département
          // (ex. « DALOA » et « Daloa »), au lieu de créer un doublon de classement.
          const localityKey = normalizeGeoName(locality);
          const departmentId = rawDepartmentId || departmentIdByName.get(localityKey) || "";
          const regionId = rawRegionId || String(departmentById.get(departmentId)?.region_id || regionIdByName.get(localityKey) || "");
          const districtId = rawDistrictId;
          const addToZone = (zoneKey: string, zoneName: string, niveau: "Région" | "District") => {
            if (!zoneKey || !zoneName) return;
            const row = zoneScores.get(zoneKey) || { id: zoneKey, nom: zoneName, niveau, score: 0, sales: 0, salesHa: 0, interventions: 0, interventionsHa: 0 };
            if (kind === "sale") { row.sales += 1; row.salesHa += Math.max(0, hectares); }
            else { row.interventions += 1; row.interventionsHa += Math.max(0, hectares); }
            row.score += 1;
            zoneScores.set(zoneKey, row);
          };
          addToZone(regionId ? "region:" + regionId : "", regionNameById.get(regionId) || "", "Région");
          addToZone(districtId ? "district:" + districtId : "", districtNameById.get(districtId) || "", "District");
        };
        monthSales.forEach((item: any) => {
          const actorId = String(item.commercial_id || item.created_by || "");
          const parcel = parcellesById.get(String(item.parcelle_id || ""));
          const hectares = Number(item.total_hectares ?? item.superficie_ha ?? 0);
          addZoneActivity(item, null, parcel, actorId, String(item.validation_at || item.created_at || ""), "sale", hectares);
        });
        monthInterventions.forEach((item: any) => {
          const actorId = String(item.agent_technique_id || "");
          const plantation = plantationsById.get(String(item.plantation_id || ""));
          const parcel = parcellesById.get(String(item.parcelle_id || plantation?.parcelle_id || ""));
          addZoneActivity(clientsById.get(String(item.client_id || "")), plantation, parcel, actorId, String(item.date_intervention || ""), "intervention", Number(plantation?.superficie_ha || 0));
        });

        const rankedRegions = [...zoneScores.values()].filter((item) => item.niveau === "Région" && item.score > 0).sort((a, b) => b.score - a.score || a.nom.localeCompare(b.nom, "fr"));
        const rankedDistricts = [...zoneScores.values()].filter((item) => item.niveau === "District" && item.score > 0).sort((a, b) => b.score - a.score || a.nom.localeCompare(b.nom, "fr"));
        const topZones = [rankedRegions[0], rankedDistricts[0]].filter(Boolean);
        const topTeams = [...monthlyTeamScores.values()].filter((item) => item.score > 0).sort((a, b) => b.score - a.score || a.nom.localeCompare(b.nom, "fr"));
        setMonthlyHighlights({ periodLabel, zones: topZones, teams: topTeams, bestSeller, bestTechnician });
      }

      // Le pilotage technique couvre toutes les plantations et tous les parcours visibles,
      // y compris les bénéficiaires particuliers ayant une intervention enregistrée.
      const technicalClients = allExternalClients.filter((c: any) =>
        /^(AC_C|AC_B)/i.test(String(c.id_unique || "").trim()) &&
        c.compte_actif === true &&
        !["archive", "supprime", "supprimé"].includes(String(c.statut_global || "").toLowerCase()) &&
        Boolean(c.paiement_initial_paye_at || c.pi_paye_at)
      );
      const technicalClientIds = new Set([
        ...technicalClients.map((c: any) => c.id).filter(Boolean),
        ...interventions.map((i: any) => i.client_id).filter(Boolean),
      ]);
      const technicalPlantationIds = new Set(scopedPlantations.map((p: any) => p.id));
      const scopedInterventions = interventions.filter((i: any) =>
        (i.plantation_id && technicalPlantationIds.has(i.plantation_id)) ||
        (i.client_id && technicalClientIds.has(i.client_id))
      );
      const scopedVisitReports = visitReports.filter((r: any) =>
        technicalPlantationIds.has(r.plantation_id) || (r.client_id && technicalClientIds.has(r.client_id))
      );
      const scopedTickets = technicalTickets.filter((t: any) =>
        (t.plantation_id && technicalPlantationIds.has(t.plantation_id)) || (t.client_id && technicalClientIds.has(t.client_id))
      );
      const normalizeTechnicalStatus = (value: unknown) => String(value || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
      const technicalCompletedStatuses = new Set(["termine", "terminee", "valide", "validee", "complete", "complet", "realise", "realisee", "acheve", "achevee"]);
      const isTechnicalCompleted = (value: unknown) => technicalCompletedStatuses.has(normalizeTechnicalStatus(value));
      const technicalTodayKey = new Date().toISOString().slice(0, 10);
      const contractedHa = scopedPlantations.reduce((sum: number, p: any) => sum + Math.max(0, Number(p.superficie_ha ?? p.superficie_activee ?? 0)), 0);
      const technicalPlantedHa = sumPlantedArea(scopedPlantations);
      const plantsPlanned = scopedPlantations.reduce((sum: number, p: any) => sum + Math.max(0, Number(p.nombre_plants_prevus || 0)), 0);
      const plantsInstalled = scopedPlantations.reduce((sum: number, p: any) => sum + Math.max(0, Number(p.nombre_plants_mis_en_terre || 0)), 0);
      const successRateRows = scopedPlantations.filter((p: any) => p.taux_reussite != null);
      const successRateAverage = successRateRows.length
        ? Math.round(successRateRows.reduce((sum: number, p: any) => sum + Number(p.taux_reussite || 0), 0) / successRateRows.length)
        : 0;
      const clientOfferById = new Map<string, string>(allExternalClients.map((c: any) => [
        String(c.id),
        `${c.famille_offre || ""} ${c.formule_code || ""} ${c.formule_nom || ""}`.toUpperCase(),
      ] as [string, string]));
      const preparationEligibleIds = new Set([...technicalClientIds].filter((id: string) => {
        const offer = clientOfferById.get(String(id)) || "";
        if (offer.includes("PALMTERROIR")) return false;
        if (/PALMINVEST|TERRAPALM/.test(offer)) return true;
        return scopedInterventions.some((i: any) =>
          String(i.client_id) === String(id) && ["defrichage", "nettoyage"].includes(String(i.type_intervention || "").toLowerCase())
        );
      }));
      const nonconformingStages = scopedInterventions.filter((i: any) =>
        ["defrichage", "nettoyage"].includes(String(i.type_intervention || "").toLowerCase()) &&
        (clientOfferById.get(String(i.client_id)) || "").includes("PALMTERROIR")
      ).length;
      const interventionsDone = scopedInterventions.filter((i: any) => isTechnicalCompleted(i.statut)).length;
      const interventionsLate = scopedInterventions.filter((i: any) => !isTechnicalCompleted(i.statut) && String(i.date_intervention || "").slice(0, 10) < technicalTodayKey).length;
      const followupsOverdue = scopedVisitReports.filter((r: any) => r.prochaine_intervention && String(r.prochaine_intervention).slice(0, 10) < technicalTodayKey).length;
      const visitsDue = scopedPlantations.filter((p: any) => p.prochaine_visite && String(p.prochaine_visite).slice(0, 10) <= technicalTodayKey).length;
      const gpsMissing = scopedPlantations.filter((p: any) => p.localisation_gps_lat == null || p.localisation_gps_lng == null).length;
      const closedTicketStatuses = new Set(["resolu", "ferme", "cloture", "termine", "annule"]);
      const openTickets = scopedTickets.filter((t: any) => !closedTicketStatuses.has(normalizeTechnicalStatus(t.statut))).length;
      const criticalTickets = scopedTickets.filter((t: any) => !closedTicketStatuses.has(normalizeTechnicalStatus(t.statut)) && ["critique", "haute", "urgent", "critical", "high"].includes(normalizeTechnicalStatus(t.priorite))).length;
      setTechnicalMetrics({
        contractedHa,
        plantedHa: technicalPlantedHa,
        surfaceRate: contractedHa > 0 ? Math.round((technicalPlantedHa / contractedHa) * 100) : 0,
        plantsPlanned,
        plantsInstalled,
        plantRate: plantsPlanned > 0 ? Math.round((plantsInstalled / plantsPlanned) * 100) : 0,
        successRateAverage,
        successRateReported: successRateRows.length,
        nonconformingStages,
        interventionsTotal: scopedInterventions.length,
        interventionsDone,
        interventionsLate,
        visitReports: scopedVisitReports.length,
        followupsOverdue,
        visitsDue,
        gpsMissing,
        plantationsTotal: scopedPlantations.length,
        openTickets,
        criticalTickets,
      });

      const cycleTypes = [
        { code: "validation_parcelle", label: "Parcelle", eligible: technicalClientIds },
        { code: "defrichage", label: "Défrichage", eligible: preparationEligibleIds },
        { code: "nettoyage", label: "Nettoyage", eligible: preparationEligibleIds },
        { code: "piquetage", label: "Piquetage", eligible: technicalClientIds },
        { code: "trouaison", label: "Trouaison", eligible: technicalClientIds },
        { code: "mise_en_terre", label: "Mise en terre", eligible: technicalClientIds },
      ];
      setCycle(cycleTypes.map(({ code, label, eligible }) => {
        const rows = scopedInterventions.filter((i: any) =>
          eligible.has(i.client_id) && String(i.type_intervention || "").toLowerCase() === code
        );
        const doneClientIds = new Set(rows.filter((i: any) => isTechnicalCompleted(i.statut))
          .map((i: any) => i.client_id).filter(Boolean));
        const total = eligible.size;
        const done = doneClientIds.size;
        return { label, total, done, pct: total ? Math.round((done / total) * 100) : 0 };
      }));

      const regionMap = new Map<string, string>(regions.map((r: any) => [String(r.id), String(r.nom)]));
      const regionCounts = new Map<string, number>();
      scopedPlantations.forEach((plantation: any) => {
        const name = regionMap.get(String(plantation.region_id || "")) || "À géolocaliser";
        regionCounts.set(name, (regionCounts.get(name) || 0) + 1);
      });
      setRegional([...regionCounts.entries()].map(([name, value]) => ({ name, value })).sort((a, b) => b.value - a.value).slice(0, 8));

      const diasporaDistrict = districts.find((district: any) => normalizeGeoName(district.nom) === "diaspora");
      const activeDistrictIds = new Set(districts.filter((district: any) => district.est_actif === true).map((district: any) => String(district.id)));
      const districtNames = new Set(["abidjan","yamoussoukro"]);
      const activeZones = [
        ...regions.map((region:any)=>({ ...region, isDiaspora:false, niveau:districtNames.has(normalizeGeoName(region.nom))?"District":"Région", code:getRegionCode(String(region.nom||"")), isActive:region.est_active===true && activeDistrictIds.has(String(region.district_id||"")) })),
        ...(diasporaDistrict?[{id:`diaspora:${diasporaDistrict.id}`,nom:"Diaspora",isDiaspora:true,niveau:"District",code:"DIA",districtId:diasporaDistrict.id,isActive:diasporaDistrict.est_actif===true}]:[]),
      ];
      const clientBelongsToZone = (client:any,zone:any) => zone.isDiaspora ? String(client?.district_id||"")===String(zone.districtId) : String(client?.region_id||"")===String(zone.id);
      const clientsByIdForZones = new Map<string,any>(clients.map((client:any)=>[String(client.id),client]));
      const commercialIdsForZones = new Set(commercialClients.map((client:any)=>String(client.id)));
      const ignoredSaleStates = new Set(["annule","annulee","cancelled","canceled","refuse","refusee","supprime","supprimee"]);
      const normalizeZoneStatus = (value:unknown)=>String(value||"").normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase();
      const currentMonthKey = `${nowForFinance.getFullYear()}-${String(nowForFinance.getMonth()+1).padStart(2,"0")}`;
      const saleRowsByRegion = new Map<string,{sales:number;monthlySales:number;hectares:number}>();
      acquisitions.forEach((acquisition:any)=>{
        if(!commercialIdsForZones.has(String(acquisition.client_id||"")))return;
        if(ignoredSaleStates.has(normalizeZoneStatus(acquisition.statut))||ignoredSaleStates.has(normalizeZoneStatus(acquisition.statut_technique)))return;
        const client=clientsByIdForZones.get(String(acquisition.client_id));
        const zone=activeZones.find((candidate:any)=>clientBelongsToZone(client,candidate));
        if(!zone)return;
        const row=saleRowsByRegion.get(String(zone.id))||{sales:0,monthlySales:0,hectares:0};
        row.sales+=1;
        if(String(acquisition.created_at||"").slice(0,7)===currentMonthKey)row.monthlySales+=1;
        row.hectares+=Math.max(0,Number(acquisition.superficie_ha||0));
        saleRowsByRegion.set(String(zone.id),row);
      });
      const commercialRanking=activeZones.map((region:any)=>{
        const row=saleRowsByRegion.get(String(region.id))||{sales:0,monthlySales:0,hectares:0};
        return {id:region.id,name:region.nom,code:region.code,niveau:region.niveau,isActive:region.isActive,sales:row.sales,monthlySales:row.monthlySales,hectares:row.hectares};
      }).sort((a:any,b:any)=>b.sales-a.sales||b.hectares-a.hectares||a.name.localeCompare(b.name,"fr"));
      const technicalRanking=activeZones.map((region:any)=>{
        const rows=scopedPlantations.filter((plantation:any)=>region.isDiaspora?clientBelongsToZone(clientsByIdForZones.get(String(plantation.client_id||"")),region):String(plantation.region_id||"")===String(region.id)||clientBelongsToZone(clientsByIdForZones.get(String(plantation.client_id||"")),region));
        const managedHa=rows.reduce((sum:number,plantation:any)=>sum+Math.max(0,Number(plantation.superficie_ha||0)),0);
        const plantedHa=rows.reduce((sum:number,plantation:any)=>sum+Math.min(Math.max(0,Number(plantation.superficie_ha||0))||Number.POSITIVE_INFINITY,Math.max(0,Number(plantation.surface_reellement_plantee??plantation.superficie_activee??0))),0);
        const regionPlantationIds=new Set(rows.map((plantation:any)=>String(plantation.id)));
        const regionInterventions=interventions.filter((item:any)=>regionPlantationIds.has(String(item.plantation_id||""))||clientBelongsToZone(clientsByIdForZones.get(String(item.client_id||"")),region));
        const completedInterventions=regionInterventions.filter((item:any)=>["realisee","terminee","effectuee","validee"].includes(normalizeZoneStatus(item.statut)));
        const maintenancePlantationIds=new Set(completedInterventions.filter((item:any)=>/entretien|maintenance|nettoyage|desherbage|désherbage/i.test(String(item.type_intervention||""))).map((item:any)=>String(item.plantation_id||"")));
        const maintainedHa=rows.filter((plantation:any)=>maintenancePlantationIds.has(String(plantation.id))).reduce((sum:number,plantation:any)=>sum+Math.max(0,Number(plantation.superficie_ha||0)),0);
        const successRows=rows.filter((plantation:any)=>plantation.taux_reussite!==null&&plantation.taux_reussite!==undefined&&Number.isFinite(Number(plantation.taux_reussite)));
        const successRate=successRows.length?successRows.reduce((sum:number,plantation:any)=>sum+Math.max(0,Math.min(100,Number(plantation.taux_reussite))),0)/successRows.length:null;
        const plantingRate=managedHa>0?Math.min(100,plantedHa/managedHa*100):null, maintenanceRate=managedHa>0?Math.min(100,maintainedHa/managedHa*100):null, interventionRate=regionInterventions.length?completedInterventions.length/regionInterventions.length*100:null;
        const components=[plantingRate,maintenanceRate,successRate,interventionRate].filter((value):value is number=>value!==null);
        const score=components.length?Math.round(components.reduce((sum,value)=>sum+value,0)/components.length):0;
        const monthlyInterventions=regionInterventions.filter((item:any)=>String(item.date_intervention||item.created_at||"").slice(0,7)===currentMonthKey).length;
        return {id:region.id,name:region.nom,code:region.code,niveau:region.niveau,isActive:region.isActive,score,managedHa,plantedHa,maintainedHa,successRate,plantingRate,maintenanceRate,interventionRate,interventions:regionInterventions.length,monthlyInterventions,completedInterventions:completedInterventions.length};
      }).sort((a:any,b:any)=>b.score-a.score||b.managedHa-a.managedHa||a.name.localeCompare(b.name,"fr"));
      const landRanking=activeZones.map((region:any)=>{
        const rows=parcelles.filter((parcel:any)=>!parcel.archived_at&&(region.isDiaspora?String(parcel.district_id||"")===String(region.districtId):String(parcel.region_id||"")===String(region.id)));
        const monthlyRows=rows.filter((parcel:any)=>String(parcel.created_at||"").slice(0,7)===currentMonthKey);
        return {id:region.id,name:region.nom,code:region.code,niveau:region.niveau,isActive:region.isActive,mobilizedHa:rows.reduce((sum:number,parcel:any)=>sum+Math.max(0,Number(parcel.surface_totale_ha||0)),0),monthlyMobilizedHa:monthlyRows.reduce((sum:number,parcel:any)=>sum+Math.max(0,Number(parcel.surface_totale_ha||0)),0),parcels:rows.length,monthlyParcels:monthlyRows.length,ownerHa:rows.reduce((sum:number,parcel:any)=>sum+Math.max(0,Number(parcel.surface_proprietaire_ha||0)),0),agriCapitalHa:rows.reduce((sum:number,parcel:any)=>sum+Math.max(0,Number(parcel.surface_agricapital_ha||0)),0)};
      }).sort((a:any,b:any)=>b.mobilizedHa-a.mobilizedHa||b.parcels-a.parcels||a.name.localeCompare(b.name,"fr"));
      setRegionalRankings({ commercial: commercialRanking, technical: technicalRanking, land: landRanking });

      const quarterStartMonth = Math.floor(nowForFinance.getMonth() / 3) * 3;
      const quarterMonths: any[] = [];
      for (let offset = 0; offset < 3; offset++) {
        const monthDate = new Date(nowForFinance.getFullYear(), quarterStartMonth + offset, 1);
        const monthKey = String(monthDate.getFullYear()) + "-" + String(monthDate.getMonth()+1).padStart(2,"0");
        const monthCollected = commercialValidPayments
          .filter((p: any) => String(p.date_paiement || p.created_at || "").slice(0, 7) === monthKey &&
            String(p.type_paiement || "").toUpperCase() === "MENSUALITE" && p.est_paiement_initial !== true)
          .reduce((sum: number, p: any) => sum + Number(p.montant_paye ?? p.montant ?? 0), 0);
        const monthForecast = calculateMonthlyInstallmentForecast({
          clients: commercialClients,
          acquisitions,
          month: monthDate,
        });
        const monthGap = Math.max(0, monthForecast - monthCollected);
        quarterMonths.push({
          mois: monthDate.toLocaleDateString("fr-FR", { month: "long" }),
          prevision: monthForecast,
          encaisse: monthCollected,
          ecart: monthGap,
          encaissePct: monthForecast > 0 ? Math.min(100, monthCollected / monthForecast * 100) : 0,
          ecartPct: monthForecast > 0 ? Math.min(100, monthGap / monthForecast * 100) : 0,
        });
      }
      setMonthly(quarterMonths);

      const newAlerts: any[] = [];
      if (canPayments && overdue.length) newAlerts.push({ type: "error", message: `${overdue.length} paiement(s) arrivé(s) à échéance et non réglé(s) — ${money(overdueAmount)}`, href: "/paiements" });
      const technicalAlerts = scopedPlantations.filter((p: any) => p.statut_global !== "en_production" && (p.alerte_non_paiement || p.alerte_visite_retard));
      if (canTechnical && technicalAlerts.length) newAlerts.push({ type: "warning", message: `${technicalAlerts.length} plantation(s) nécessitent une intervention`, href: "/plantations" });
      setAlerts(newAlerts);

      const superficieGroups = [
        { label: "1 ha", min: 1, max: 1 },
        { label: "2 ha", min: 2, max: 2 },
        { label: "3–5 ha", min: 3, max: 5 },
        { label: "5–10 ha", min: 5, max: 10 },
        { label: "10–50 ha", min: 10, max: 50 },
        { label: "50–100 ha", min: 50, max: 100 },
        { label: "100+ ha", min: 100, max: Number.POSITIVE_INFINITY },
      ];
      setTopClients(
        superficieGroups.map((group) => ({
          label: group.label,
          count: commercialClients.filter((client: any) => {
            const ha = Number(client.total_hectares || 0);
            if (group.min === group.max) return Math.round(ha * 100) / 100 === group.min;
            return ha >= group.min && ha < group.max;
          }).length,
        }))
      );

    } catch (error) {
      console.error("Erreur dashboard:", error);
    } finally {
      setLoading(false);
    }
  }, [canClients, canLeads, canOwners, canParcelles, canPlantations, canPayments, canFinance, canTechnical, canTickets, canCommissions, canPortfolios, canCommercialTeamPerformance, canTechnicalTeamPerformance, canDashboardExecutiveFinance]);

  useEffect(() => {
    // Le classement et les statistiques basculent automatiquement au nouveau mois civil
    // même si le tableau de bord reste ouvert sans événement Realtime.
    const monthKey = () => {
      const parts = new Intl.DateTimeFormat("en-CA", { timeZone: "Africa/Abidjan", year: "numeric", month: "2-digit" }).formatToParts(new Date());
      const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
      return String(values.year) + "-" + String(values.month);
    };
    let activeMonth = monthKey();
    const timer = window.setInterval(() => {
      const nextMonth = monthKey();
      if (nextMonth !== activeMonth) {
        activeMonth = nextMonth;
        void fetchStats(true);
      }
    }, 60_000);
    return () => window.clearInterval(timer);
  }, [fetchStats]);

  useEffect(() => {
    // Données récentes déjà affichées : simple actualisation silencieuse, sans clignotement.
    if (cached && Date.now() - cached.at < SNAPSHOT_FRESH_MS) return;
    void fetchStats(Boolean(cached));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [fetchStats]);
  useEffect(() => {
    const owner = profile?.user_id || profile?.id || "";
    if (loading || !owner) return;
    dashboardSnapshot = { userId: owner, at: Date.now(), data: { stats, recentClients, recentPayments, monthly, offerPerformance, cycle, technicalMetrics, alerts, topClients, regional, teamPerformance, monthlyHighlights } };
  }, [loading, profile?.user_id, profile?.id, stats, recentClients, recentPayments, monthly, offerPerformance, cycle, technicalMetrics, alerts, topClients, regional, teamPerformance, monthlyHighlights]);
  const lastRealtimeRefresh = useRef(0);
  const realtimeRefreshTimer = useRef<number | null>(null);
  const refreshSilently = useCallback(() => {
    // Quinze abonnements Realtime alimentent ce tableau de bord.
    // Regrouper les rafales d'événements évite de relancer 28 requêtes à chaque écriture.
    if (realtimeRefreshTimer.current !== null) return;
    const elapsed = Date.now() - lastRealtimeRefresh.current;
    const delay = Math.max(1200, 15000 - elapsed);
    realtimeRefreshTimer.current = window.setTimeout(() => {
      realtimeRefreshTimer.current = null;
      lastRealtimeRefresh.current = Date.now();
      void fetchStats(true);
    }, delay);
  }, [fetchStats]);

  useEffect(() => () => {
    if (realtimeRefreshTimer.current !== null) window.clearTimeout(realtimeRefreshTimer.current);
  }, []);
  useRealtime({ table: "clients", onChange: refreshSilently });
  useRealtime({ table: "plantations", onChange: refreshSilently });
  useRealtime({ table: "paiements", onChange: refreshSilently });
  useRealtime({ table: "interventions_techniques", onChange: refreshSilently });
  useRealtime({ table: "rapports_visites_techniques", onChange: refreshSilently });
  useRealtime({ table: "tickets_techniques", onChange: refreshSilently });
  useRealtime({ table: "commissions", onChange: refreshSilently });
  useRealtime({ table: "portefeuilles", onChange: refreshSilently });
  useRealtime({ table: "leads", onChange: refreshSilently });
  useRealtime({ table: "promotions", onChange: refreshSilently });
  useRealtime({ table: "documents_acquisition", onChange: refreshSilently });
  useRealtime({ table: "parcelles", onChange: refreshSilently });
  useRealtime({ table: "proprietaires_terres", onChange: refreshSilently });
  useRealtime({ table: "conventions_foncieres", onChange: refreshSilently });
  useRealtime({ table: "independent_service_customers", onChange: refreshSilently });
  useRealtime({ table: "independent_service_proformas", onChange: refreshSilently });


  const kpis: any[] = [
    { label:"Foncier & plantations", icon:LandPlot, href:"/proprietaires-terres", show:canOwners || canParcelles || canPlantations || canTechnical, metrics:[
      ...(canParcelles || canPlantations ? [
        {group:"Foncier",label:"Surface conventionnée",value:num(stats.partnershipTotalHa)+" ha",href:"/proprietaires-terres"},
        {group:"Foncier",label:"Part AgriCapital",value:num(stats.agriCapitalAreaHa)+" ha",href:"/proprietaires-terres"},
        {group:"Foncier",label:"Attribuée aux clients",value:num(stats.agriCapitalSoldToClientsHa)+" ha",href:"/proprietaires-terres"},
        {group:"Foncier",label:"Disponible",value:num(stats.foncierRemainingHa)+" ha",href:"/proprietaires-terres"},
      ] : []),
      ...(canPlantations || canTechnical ? [
        {group:"Agriculture",label:"Plantations suivies",value:stats.plantations,href:"/plantations"},
        {group:"Agriculture",label:"Superficie plantée",value:num(stats.plantedHa)+" ha",href:"/plantations"},
        {group:"Agriculture",label:"Surface contractualisée",value:num(stats.engagedHa)+" ha",href:"/acquisitions"},
        ...(technicalMetrics.interventionsLate > 0 ? [{group:"Agriculture",label:"Retards terrain",value:technicalMetrics.interventionsLate,href:"/terrain"}] : []),
      ] : []),
    ]},
  ];

  const summaryTiles: Array<{ label: string; value: string | number; href: string; icon: any; alert?: boolean }> = [
    ...(canClients ? [
      { label: "Clients", value: stats.clients, href: "/acquisitions", icon: Users },
      ...(stats.clientsPendingValidation > 0 ? [{ label: "À valider", value: stats.clientsPendingValidation, href: "/acquisitions/validation", icon: FileCheck, alert: true }] : []),
    ] : []),
    ...(canLeads ? [{ label: "Leads", value: stats.leads, href: "/leads", icon: Target }, { label: "Prospects", value: stats.prospects, href: "/leads", icon: Target }] : []),
    ...(canPayments && stats.overdueCount > 0 ? [{ label: "Impayés", value: stats.overdueCount, href: "/paiements", icon: AlertCircle, alert: true }] : []),
    ...(canOwners ? [{ label: "Propriétaires", value: stats.proprietaires, href: "/proprietaires-terres", icon: LandPlot }] : []),
    ...(canPlantations || canTechnical ? [
      { label: "Planté", value: num(stats.patrimoineTotalHa) + " ha", href: "/plantations", icon: Sprout },
      { label: "À planter", value: num(stats.remainingHa) + " ha", href: "/plantations", icon: Tractor },
      ...(technicalMetrics.interventionsLate > 0 ? [{ label: "Retards terrain", value: technicalMetrics.interventionsLate, href: "/terrain", icon: AlertCircle, alert: true }] : []),
    ] : []),
  ].slice(0, 8);
  const bestCommercialTeam = monthlyHighlights.teams?.find((team: any) => String(team.type).includes("commercial")) || null;
  const bestTechnicalTeam = monthlyHighlights.teams?.find((team: any) => String(team.type).includes("technique")) || null;

  return (
    <ProtectedRoute>
      <MainLayout>
        <div className="min-w-0 space-y-3 animate-fade-in">


          {!isClientOnly && <div className="sticky top-[5.25rem] z-20 -mx-2 space-y-2 border-b border-border/70 bg-background/95 px-2 pb-2 pt-1 shadow-sm backdrop-blur-md md:top-[4.75rem] md:-mx-4 md:px-4 lg:-mx-4 lg:px-4">
          {!isClientOnly && (
            <div className="grid w-full min-w-0 grid-cols-6 items-stretch gap-1.5 sm:gap-2">
              {canCreateAcquisition && <Button asChild className="h-auto min-h-11 w-full min-w-0 whitespace-normal px-2 py-2 text-center text-xs sm:text-sm"><Link className="flex min-w-0 w-full items-center justify-center gap-1.5 whitespace-normal break-words text-center leading-tight" to="/nouvelle-acquisition?nouveau=1"><UserPlus className="h-4 w-4 shrink-0" /><span className="hidden sm:inline">Nouveau client</span></Link></Button>}
              <Button asChild variant="outline" className="h-auto min-h-11 w-full min-w-0 whitespace-normal px-2 py-2 text-center text-xs sm:text-sm"><Link className="flex min-w-0 w-full items-center justify-center gap-1.5 whitespace-normal break-words text-center leading-tight" to="/leads?new=1&type=prospect"><UserRoundPlus className="h-4 w-4 shrink-0" /><span className="hidden sm:inline">Nouveau prospect</span></Link></Button>
              {canLeads && <Button asChild variant="outline" className="h-auto min-h-11 w-full min-w-0 whitespace-normal px-2 py-2 text-center text-xs sm:text-sm"><Link className="flex min-w-0 w-full items-center justify-center gap-1.5 whitespace-normal break-words text-center leading-tight" to="/leads?new=1"><Target className="h-4 w-4 shrink-0" /><span className="hidden sm:inline">Nouveau lead</span></Link></Button>}
              {canPayments && <Button asChild variant="outline" className="h-auto min-h-11 w-full min-w-0 whitespace-normal px-2 py-2 text-center text-xs sm:text-sm"><Link className="flex min-w-0 w-full items-center justify-center gap-1.5 whitespace-normal break-words text-center leading-tight" to="/paiements"><CreditCard className="h-4 w-4 shrink-0" /><span className="hidden sm:inline">Paiement</span></Link></Button>}
              {canPlantations && <Button asChild variant="outline" className="h-auto min-h-11 w-full min-w-0 whitespace-normal px-2 py-2 text-center text-xs sm:text-sm"><Link className="flex min-w-0 w-full items-center justify-center gap-1.5 whitespace-normal break-words text-center leading-tight" to="/plantations"><Sprout className="h-4 w-4 shrink-0" /><span className="hidden sm:inline">Plantations</span></Link></Button>}
              {canValidateDocuments && <Button asChild variant="outline" className="h-auto min-h-11 w-full min-w-0 whitespace-normal px-2 py-2 text-center text-xs sm:text-sm"><Link className="flex min-w-0 w-full items-center justify-center gap-1.5 whitespace-normal break-words text-center leading-tight" to="/acquisitions/validation"><FileCheck className="h-4 w-4 shrink-0" /><span className="hidden sm:inline">Ventes à valider</span></Link></Button>}
            </div>
          )}

          {!isClientOnly && summaryTiles.length > 0 && (
            <section aria-label="Indicateurs clés" className="grid w-full min-w-0 grid-cols-3 gap-1.5 sm:gap-2 xl:grid-cols-6">
              {summaryTiles.map((tile) => (
                <Link key={tile.label} to={tile.href} className="group min-w-0 rounded-xl border border-[#B7C8BE] bg-card px-2 py-2 sm:px-3 sm:py-2.5 transition-colors hover:bg-muted/40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#176B45]">
                  <div className="flex items-center gap-1.5 text-muted-foreground">
                    <tile.icon className={`h-3.5 w-3.5 shrink-0 ${tile.alert ? "text-destructive" : "text-[#176B45]"}`} />
                    <span className="truncate text-[9px] font-medium sm:text-[11px]">{tile.label}</span>
                  </div>
                  <p className={`mt-1 truncate text-sm font-extrabold leading-tight tabular-nums sm:text-lg ${tile.alert ? "text-destructive" : "text-foreground"}`}>{loading && !cached ? <span className="inline-block h-5 w-16 animate-pulse rounded bg-muted" /> : tile.value}</p>
                </Link>
              ))}
            </section>
          )}
          </div>}

          {!isClientOnly && (
            <section aria-label="Vue d’ensemble AgriCapital 360" className="space-y-2">
              <div className="flex w-full items-center justify-center text-center"><h2 className="text-base font-bold tracking-tight text-foreground">Vue d’ensemble</h2></div>
              {canDashboardExecutiveFinance && (
                <div className="min-w-0 rounded-xl border border-border bg-card p-3 shadow-sm sm:p-4">
                  <div className="mb-3 flex items-center justify-between gap-2">
                    <h3 className="text-sm font-bold">Finances</h3>
                    <div className="flex items-center gap-2"><Link to="/finance" aria-label="Voir les finances" title="Voir les finances" className="inline-flex h-7 w-7 shrink-0 items-center justify-center rounded-md text-primary hover:bg-primary/10"><CreditCard className="h-4 w-4" /></Link></div>
                  </div>
                  <div className="grid min-w-0 grid-cols-2 gap-2 sm:grid-cols-4">
                    <div className="rounded-lg border border-sky-200/70 bg-sky-50/80 px-3 py-2 dark:border-sky-900/50 dark:bg-sky-950/20"><p className="text-[11px] font-medium text-sky-800 dark:text-sky-300">CA prévisionnel</p><p className="mt-1 text-lg font-extrabold tabular-nums text-sky-950 dark:text-sky-100">{loading ? "…" : money(stats.forecastRevenue)}</p></div>
                    <div className="rounded-lg border border-emerald-200/70 bg-emerald-50/80 px-3 py-2 dark:border-emerald-900/50 dark:bg-emerald-950/20"><p className="text-[11px] font-medium text-emerald-800 dark:text-emerald-300">Encaissé</p><p className="mt-1 text-lg font-extrabold tabular-nums text-emerald-950 dark:text-emerald-100">{loading ? "…" : money(stats.collected)}</p></div>
                    <div className="rounded-lg border border-amber-200/70 bg-amber-50/80 px-3 py-2 dark:border-amber-900/50 dark:bg-amber-950/20"><p className="text-[11px] font-medium text-amber-800 dark:text-amber-300">À encaisser</p><p className="mt-1 text-lg font-extrabold tabular-nums text-amber-950 dark:text-amber-100">{loading ? "…" : money(stats.dueAmount)}</p></div>
                    <div className={"flex items-center justify-between gap-2 rounded-lg border px-3 py-2 " + (stats.recoveryRate >= 80 ? "border-emerald-200/70 bg-emerald-50/80 dark:border-emerald-900/50 dark:bg-emerald-950/20" : stats.recoveryRate >= 50 ? "border-sky-200/70 bg-sky-50/80 dark:border-sky-900/50 dark:bg-sky-950/20" : stats.recoveryRate >= 25 ? "border-amber-200/70 bg-amber-50/80 dark:border-amber-900/50 dark:bg-amber-950/20" : "border-rose-200/70 bg-rose-50/80 dark:border-rose-900/50 dark:bg-rose-950/20")}>
                      <div className="min-w-0 flex-1 text-center"><p className="whitespace-nowrap text-[11px] font-semibold leading-tight text-muted-foreground">Taux</p></div>
                      <div className="h-[3.75rem] w-[3.75rem] shrink-0 rounded-full p-[5px]" style={{ background: "conic-gradient(" + (stats.recoveryRate >= 80 ? "#059669" : stats.recoveryRate >= 50 ? "#0284c7" : stats.recoveryRate >= 25 ? "#d97706" : "#dc2626") + " " + Math.max(0, Math.min(100, Number(stats.recoveryRate) || 0)) + "%, hsl(var(--muted)) 0)" }} role="img" aria-label={"Taux de recouvrement : " + num(stats.recoveryRate) + " %"}>
                        <div className="flex h-full w-full items-center justify-center rounded-full bg-background text-sm font-extrabold tabular-nums">{loading ? "…" : num(stats.recoveryRate) + "%"}</div>
                      </div>
                    </div>
                  </div>
                  <div className="mt-3 border-t border-border/70 pt-3">
                    <p className="mb-2 text-[11px] font-extrabold text-foreground">Trimestre en cours</p>
                    <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-3">
                    {monthly.map((month: any) => {
                      const actualPct = month.prevision > 0 ? (month.encaisse / month.prevision) * 100 : month.encaisse > 0 ? 100 : 0;
                      const filledPct = Math.max(0, Math.min(100, actualPct));
                      const collectedColor = actualPct >= 100 ? "bg-emerald-500" : actualPct >= 60 ? "bg-sky-500" : actualPct >= 30 ? "bg-amber-500" : "bg-rose-500";
                      return <div key={month.mois} className="min-w-0 rounded-lg border border-border/70 bg-muted/20 p-3">
                        <div className="mb-2 flex items-center justify-between gap-2"><p className="text-xs font-bold capitalize">{month.mois}</p><span className="text-[10px] font-semibold tabular-nums text-muted-foreground">{Math.round(actualPct)}% encaissé</span></div>
                        <div className="mb-2 flex h-2 overflow-hidden rounded-full bg-muted" role="img" aria-label={month.mois + " : " + Math.round(actualPct) + "% encaissé"}><div className={"h-full transition-[width] duration-500 " + collectedColor} style={{ width: filledPct + "%" }} /><div className="h-full bg-amber-300 dark:bg-amber-600" style={{ width: (month.prevision > 0 ? Math.max(0, 100 - filledPct) : 0) + "%" }} /></div>
                        {[{label:"Prévisionnel",amount:month.prevision},{label:"Encaissé",amount:month.encaisse},{label:"Écart",amount:month.ecart}].map((item) => (<div key={item.label} className="flex min-w-0 items-center justify-between gap-2 py-0.5 text-[11px]"><span className="text-muted-foreground">{item.label}</span><strong className="shrink-0 tabular-nums">{money(item.amount)}</strong></div>))}
                      </div>;
                    })}
                    </div>
                  </div>
                </div>
              )}
            </section>
          )}


          {!isClientOnly && (
            <>
              <section aria-labelledby="dashboard-performance" className="min-w-0 rounded-xl border border-border bg-card p-3 sm:p-4">
                <h3 id="dashboard-performance" className="mb-4 border-b-2 border-[#036E35]/20 pb-2 text-lg font-extrabold tracking-tight text-foreground sm:text-xl">Performance par zone</h3>
                {[
                  {key:"commercial",title:"Classement commercial",rows:regionalRankings.commercial,metric:"sales",value:(row:any)=>String(row.sales),tone:"bg-sky-600"},
                  {key:"technical",title:"Classement technique",rows:regionalRankings.technical,metric:"score",value:(row:any)=>String(row.score)+"%",tone:"bg-emerald-600"},
                  {key:"land",title:"Mobilisation foncière",rows:regionalRankings.land,metric:"mobilizedHa",value:(row:any)=>num(row.mobilizedHa)+" ha",tone:"bg-amber-500"},
                ].map((group:any)=>{
                  const max=Math.max(1,...group.rows.map((row:any)=>Number(row[group.metric])||0));
                  return <div key={group.key} className="mb-5 last:mb-0">
                    <h4 className="mb-2 text-xs font-bold sm:text-sm">{group.title}</h4>
                    {group.rows.length===0?<p className="rounded-lg border border-dashed p-3 text-center text-xs text-muted-foreground">Aucune donnée disponible.</p>:<div className="grid grid-cols-4 gap-x-2 gap-y-3 border-b border-border px-1 pb-3 sm:grid-cols-8 xl:grid-cols-11">
                      {group.rows.map((row:any)=>{
                        const height=Math.max(3,(Number(row[group.metric])||0)/max*48);
                        const lines=group.key==="commercial"?[`Ventes du mois : ${row.monthlySales}`,`Ventes totales : ${row.sales}`,`Superficie vendue : ${num(row.hectares)} ha`]:group.key==="technical"?[`Interventions du mois : ${row.monthlyInterventions}`,`Interventions totales : ${row.interventions}`,`Superficie suivie : ${num(row.managedHa)} ha`]:[`Foncier mobilisé ce mois : ${num(row.monthlyMobilizedHa)} ha`,`Foncier total : ${num(row.mobilizedHa)} ha`,`Parcelles du mois : ${row.monthlyParcels}`,`Parcelles totales : ${row.parcels}`];
                        return <button key={row.id} type="button" onClick={()=>setSelectedZoneDetail({group:group.key,title:group.title,row})} title={`${row.name} (${row.code}) — ${lines.join(" · ")}`} aria-label={`${row.name}, code ${row.code}. ${lines.join(". ")}`} className="group relative flex min-w-0 flex-col items-center justify-end gap-1 rounded-md px-0.5 pt-2 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                          <span className="mb-0.5 flex items-center gap-0.5 text-[9px] font-bold tabular-nums sm:text-[10px]">{!row.isActive&&<Lock className="h-2.5 w-2.5 text-muted-foreground" aria-label="Zone non activée"/>}{group.value(row)}</span>
                          <div className={`w-7 rounded-t-md ${group.tone} transition-opacity group-hover:opacity-75`} style={{height:height+"px"}}/>
                          <span className="text-[9px] font-semibold tracking-tight text-muted-foreground">{row.code}</span>
                          <span role="tooltip" className="pointer-events-none absolute bottom-full left-1/2 z-30 mb-2 hidden w-48 -translate-x-1/2 rounded-lg border border-border bg-popover p-2 text-left text-[10px] leading-relaxed text-popover-foreground opacity-0 shadow-xl group-hover:block group-hover:opacity-100 group-focus-visible:block group-focus-visible:opacity-100 sm:w-56">
                            <strong className="mb-1 block text-xs">{row.name} · {row.code}</strong>{lines.map((line:string)=><span key={line} className="block">{line}</span>)}{!row.isActive&&<span className="mt-1 block font-semibold text-amber-700">Zone non activée</span>}
                          </span>
                        </button>;
                      })}
                    </div>}
                  </div>;
                })}
                <div className="mt-3 flex flex-wrap items-center gap-x-3 gap-y-1 border-t border-border pt-3 text-[10px] text-muted-foreground" aria-label="Codes des régions et districts">
                  {regionalRankings.commercial.map((row:any)=><span key={row.id} className="inline-flex items-center gap-1 whitespace-nowrap">{!row.isActive&&<Lock className="h-3 w-3 text-muted-foreground"/>}<strong className="text-foreground">{row.code}</strong><span>{row.name}</span></span>)}
                </div>
              </section>

              {canClients && <section aria-label="Performance par offre" className="min-w-0 rounded-xl border border-border bg-card p-3 sm:p-4">
                <h3 className="mb-2 text-sm font-bold">Offres</h3>
                
                <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-3">
                  {offerPerformance.map((item: any, itemIndex: number) => {
                    const max = Math.max(1, ...offerPerformance.map((row: any) => Number(row.hectares) || 0));
                    const pct = Math.min(100, (Number(item.hectares) || 0) / max * 100);
                    return <div key={item.code || item.name} className="min-w-0 rounded-lg border border-border/70 bg-background p-2.5">
                      <div className="mb-1 flex items-center justify-between gap-2"><span className="truncate text-xs font-semibold">{item.name}</span><strong className="shrink-0 text-sm tabular-nums">{item.clients}</strong></div>
                      <div className="h-2 overflow-hidden rounded-full bg-muted"><div className={`h-full rounded-full ${["bg-sky-600","bg-emerald-600","bg-amber-500","bg-violet-600"][itemIndex % 4]}`} style={{ width: visibleProgress(pct) + "%" }} /></div>
                      <p className="mt-1 text-[10px] text-muted-foreground">{num(item.hectares)} ha vendus</p>
                    </div>;
                  })}
                </div>
              </section>}

              <Dialog open={Boolean(selectedZoneDetail)} onOpenChange={(open) => { if (!open) setSelectedZoneDetail(null); }}>
                <DialogContent className="max-w-md">
                  <DialogHeader><DialogTitle>{selectedZoneDetail?.row?.name}</DialogTitle><DialogDescription>{selectedZoneDetail?.title} · Détails de performance de la zone</DialogDescription></DialogHeader>
                  {selectedZoneDetail?.group === "commercial" && <div className="grid grid-cols-2 gap-3 text-sm"><div><p className="text-muted-foreground">Ventes</p><strong>{selectedZoneDetail.row.sales}</strong></div><div><p className="text-muted-foreground">Superficie vendue</p><strong>{num(selectedZoneDetail.row.hectares)} ha</strong></div></div>}
                  {selectedZoneDetail?.group === "technical" && <div className="grid grid-cols-2 gap-3 text-sm">
                    <div><p className="text-muted-foreground">Score technique</p><strong>{selectedZoneDetail.row.score}%</strong></div>
                    <div><p className="text-muted-foreground">Superficie gérée</p><strong>{num(selectedZoneDetail.row.managedHa)} ha</strong></div>
                    <div><p className="text-muted-foreground">Superficie plantée</p><strong>{num(selectedZoneDetail.row.plantedHa)} ha</strong></div>
                    <div><p className="text-muted-foreground">Superficie entretenue (parcelles avec entretien réalisé)</p><strong>{num(selectedZoneDetail.row.maintainedHa)} ha</strong></div>
                    <div><p className="text-muted-foreground">Taux de réussite moyen déclaré</p><strong>{selectedZoneDetail.row.successRate == null ? "Non renseigné" : Math.round(selectedZoneDetail.row.successRate) + "%"}</strong></div>
                    <div><p className="text-muted-foreground">Taux d’interventions réalisées</p><strong>{selectedZoneDetail.row.interventionRate == null ? "Non renseigné" : Math.round(selectedZoneDetail.row.interventionRate) + "%"}</strong></div>
                    <div><p className="text-muted-foreground">Interventions réalisées / total</p><strong>{selectedZoneDetail.row.completedInterventions} / {selectedZoneDetail.row.interventions}</strong></div>
                  </div>}
                  {selectedZoneDetail?.group === "land" && <div className="grid grid-cols-2 gap-3 text-sm">
                    <div><p className="text-muted-foreground">Superficie mobilisée</p><strong>{num(selectedZoneDetail.row.mobilizedHa)} ha</strong></div>
                    <div><p className="text-muted-foreground">Parcelles</p><strong>{selectedZoneDetail.row.parcels}</strong></div>
                    <div><p className="text-muted-foreground">Part propriétaire</p><strong>{num(selectedZoneDetail.row.ownerHa)} ha</strong></div>
                    <div><p className="text-muted-foreground">Part AgriCapital</p><strong>{num(selectedZoneDetail.row.agriCapitalHa)} ha</strong></div>
                  </div>}
                </DialogContent>
              </Dialog>

<section aria-label="Pilotage foncier et agricole" className="min-w-0 space-y-4">
                {kpis.filter((k) => k.show && k.metrics.length > 0).map((k) => (
                  <section key={k.label} className="min-w-0 rounded-xl border border-border bg-card px-3 py-3 sm:px-4">
                    <h2 className="mb-3 text-sm font-bold text-foreground sm:text-base">{k.label}</h2>
                    <MetricProgressList
                      className="dashboard-metric-list"
                      items={k.metrics.map((metric: any, metricIndex: number) => {
                        const numeric = Number(String(metric.value).replace(/[^0-9,.-]/g, "").replace(",", ".")) || 0;
                        const max = Math.max(1, ...k.metrics.map((item: any) => Number(String(item.value).replace(/[^0-9,.-]/g, "").replace(",", ".")) || 0));
                        const variants = ["number", "segments", "bar", "number"] as const;
                        return {
                          label: metric.label,
                          mobileLabel: metric.mobileLabel,
                          value: loading ? "…" : metric.value,
                          progress: metric.progress ?? (numeric / max * 100),
                          variant: metric.variant ?? variants[metricIndex % variants.length],
                          href: metric.href || k.href,
                        };
                      })}
                    />
                  </section>
                ))}
              </section>


              <section aria-labelledby="dashboard-ops-performance" className="grid min-w-0 grid-cols-[repeat(auto-fit,minmax(min(100%,20rem),1fr))] items-start gap-3 rounded-2xl border border-border bg-muted/20 p-3 shadow-sm sm:p-4">
                <div className="col-span-full"><h2 id="dashboard-ops-performance" className="text-base font-extrabold uppercase tracking-wide sm:text-lg">Opérations</h2></div>
              {canPlantations && stats.plantations > 0 && cycle.some((c: any) => c.total > 0) && (
                <section aria-labelledby="dashboard-operations" className="min-w-0 space-y-3 rounded-xl border border-border bg-card p-3 sm:p-4">
                  <div><h3 id="dashboard-operations" className="text-sm font-bold">Opérations & suivi technique</h3></div>
                <div className="min-w-0">
                  <Card className="min-w-0">
                    <CardHeader className="p-3 pb-1"><CardTitle className="flex items-center gap-2 whitespace-nowrap text-sm"><Tractor className="h-4 w-4 shrink-0 text-primary" />Parcours de plantation</CardTitle></CardHeader>
                    <CardContent className="min-w-0 space-y-1 p-3">
                      {cycle.map((c) => (
                        <div key={c.label} title={c.label} className="grid min-w-0 grid-cols-[minmax(0,1fr)_minmax(68px,auto)_minmax(72px,1fr)] items-center gap-2 border-b border-border/60 py-2 last:border-0">
                          <span className="min-w-0 truncate text-xs font-medium text-muted-foreground">{c.label}</span>
                          <span className="whitespace-nowrap text-xs font-semibold tabular-nums text-foreground">{c.done}/{c.total} · {c.pct}%</span>
                          <Progress className="h-1.5 min-w-0" value={c.pct} />
                        </div>
                      ))}
                    </CardContent>
                  </Card>
                </div>
                </section>
              )}

                            {!isClientOnly && (
                <section aria-labelledby="dashboard-monthly-leaders" className="min-w-0 rounded-xl border border-border bg-card p-3 shadow-sm sm:p-4">
                  <div className="mb-3 flex items-center justify-between gap-2">
                    <h3 id="dashboard-monthly-leaders" className="text-sm font-bold">Classement du mois</h3>
                    <Badge variant="secondary" className="shrink-0 text-[10px] capitalize">{monthlyHighlights.periodLabel}</Badge>
                  </div>
                  <div className="grid min-w-0 grid-cols-1 gap-3 md:grid-cols-2 2xl:grid-cols-4">
                    <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2 2xl:col-span-4 2xl:grid-cols-4">
                      {monthlyHighlights.bestSeller ? <div className="flex min-w-0 items-center gap-2 rounded-lg border border-amber-200/70 bg-amber-50/50 px-3 py-2"><span className="text-xl" aria-label="Première place">🥇</span><div className="min-w-0"><p className="text-[10px] font-semibold text-amber-900">Meilleur commercial</p><p className="truncate text-xs font-bold" title={monthlyHighlights.bestSeller.nom}>{monthlyHighlights.bestSeller.nom}</p><p className="text-[10px] text-slate-500">{monthlyHighlights.bestSeller.score} {monthlyHighlights.bestSeller.score === 1 ? "vente" : "ventes"} ({num(monthlyHighlights.bestSeller.hectares)} ha)</p></div></div> : <div className="flex items-center gap-2 rounded-lg border bg-muted/20 px-3 py-2"><span className="text-xl">🥇</span><div><p className="text-[10px] font-semibold">Meilleur commercial</p><p className="text-xs font-bold">—</p><p className="text-[10px] text-muted-foreground">0 vente · 0 ha</p></div></div>}
                      {monthlyHighlights.bestTechnician ? <div className="flex min-w-0 items-center gap-2 rounded-lg border border-violet-200/70 bg-violet-50/50 px-3 py-2"><span className="text-xl" aria-label="Deuxième place">🥈</span><div className="min-w-0"><p className="text-[10px] font-semibold text-violet-900">Meilleur technicien</p><p className="truncate text-xs font-bold" title={monthlyHighlights.bestTechnician.nom}>{monthlyHighlights.bestTechnician.nom}</p><p className="text-[10px] text-slate-500">{monthlyHighlights.bestTechnician.score} {monthlyHighlights.bestTechnician.score === 1 ? "intervention" : "interventions"} ({num(monthlyHighlights.bestTechnician.hectares)} ha)</p></div></div> : <div className="flex items-center gap-2 rounded-lg border bg-muted/20 px-3 py-2"><span className="text-xl">🥈</span><div><p className="text-[10px] font-semibold">Meilleur technicien</p><p className="text-xs font-bold">—</p><p className="text-[10px] text-muted-foreground">0 intervention · 0 ha</p></div></div>}
                      {bestCommercialTeam ? <div className="flex min-w-0 items-center gap-2 rounded-lg border border-sky-200/70 bg-sky-50/60 px-3 py-2"><Users className="h-4 w-4 shrink-0 text-sky-700" /><div className="min-w-0"><p className="text-[10px] font-semibold text-sky-900">Meilleure équipe commerciale</p><p className="truncate text-xs font-bold text-slate-900" title={bestCommercialTeam.nom}>{bestCommercialTeam.nom}</p><p className="text-[10px] text-slate-500">{bestCommercialTeam.sales} {bestCommercialTeam.sales === 1 ? "vente" : "ventes"} ({num(bestCommercialTeam.salesHa)} ha)</p></div></div> : <div className="flex items-center gap-2 rounded-lg border bg-muted/20 px-3 py-2"><Users className="h-4 w-4 shrink-0 text-muted-foreground"/><div><p className="text-[10px] font-semibold">Meilleure équipe commerciale</p><p className="text-xs font-bold">—</p><p className="text-[10px] text-muted-foreground">0 vente · 0 ha</p></div></div>}
                      {bestTechnicalTeam ? <div className="flex min-w-0 items-center gap-2 rounded-lg border border-violet-200/70 bg-violet-50/60 px-3 py-2"><Users className="h-4 w-4 shrink-0 text-violet-700" /><div className="min-w-0"><p className="text-[10px] font-semibold text-violet-900">Meilleure équipe technique</p><p className="truncate text-xs font-bold text-slate-900" title={bestTechnicalTeam.nom}>{bestTechnicalTeam.nom}</p><p className="text-[10px] text-slate-500">{bestTechnicalTeam.interventions} {bestTechnicalTeam.interventions === 1 ? "intervention" : "interventions"} ({num(bestTechnicalTeam.interventionsHa)} ha)</p></div></div> : <div className="flex items-center gap-2 rounded-lg border bg-muted/20 px-3 py-2"><Users className="h-4 w-4 shrink-0 text-muted-foreground"/><div><p className="text-[10px] font-semibold">Meilleure équipe technique</p><p className="text-xs font-bold">—</p><p className="text-[10px] text-muted-foreground">0 intervention · 0 ha</p></div></div>}
                    </div>
                    <div className="min-w-0 rounded-lg border border-emerald-200/70 bg-emerald-50/40 p-3 md:col-span-2 2xl:col-span-4">
                      <div className="mb-2 flex items-center gap-2 text-xs font-bold text-emerald-900"><MapPin className="h-4 w-4" />Zones en tête</div>
                      {monthlyHighlights.zones.length === 0 ? <p className="rounded-lg border border-dashed border-emerald-200 bg-white/70 p-3 text-center text-xs text-muted-foreground">Aucune zone classée pour ce mois.</p> : <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-4">
                        {monthlyHighlights.zones.map((item: any) => <div key={item.id} className="flex min-w-0 items-start gap-2 rounded-lg bg-white/90 px-2.5 py-2"><span className="mt-0.5 h-2 w-2 shrink-0 rounded-full bg-emerald-600" aria-hidden="true" /><div className="min-w-0 flex-1"><p className="text-[9px] font-semibold uppercase tracking-wide text-emerald-700">{item.niveau}</p><strong className="block truncate text-xs text-slate-900">{item.nom}</strong><p className="mt-1 text-[10px] text-slate-500">{item.sales} {item.sales === 1 ? "vente" : "ventes"} ({num(item.salesHa)} ha) · {item.interventions} {item.interventions === 1 ? "intervention" : "interventions"} ({num(item.interventionsHa)} ha)</p></div></div>)}
                      </div>}
                    </div>
                  </div>
                </section>
              )}
              </section>

              {(canPlantations || canClients || canPayments || canTechnical || canLeads) && (
              <section aria-labelledby="dashboard-activity" className="space-y-3 rounded-2xl border border-border bg-card p-3 shadow-sm sm:p-4">
                <div><h2 id="dashboard-activity" className="text-lg font-extrabold uppercase tracking-wide">Activité & carte</h2></div>
              {canPlantations && <Suspense fallback={<div className="h-48 animate-pulse rounded-xl bg-muted" />}><PlantationsMap /></Suspense>}

              {((canClients && recentClients.length > 0) || (canPayments && recentPayments.length > 0)) && (
              <div className="rounded-xl border border-border bg-muted/20 p-2.5 sm:p-3">
                <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                  <h3 className="text-sm font-extrabold uppercase tracking-wide">Clients et paiements récents</h3>
                  <Input value={recentSearch} onChange={e=>setRecentSearch(e.target.value)} placeholder="Rechercher un client, un paiement, un identifiant ou une référence…" className="h-9 w-full sm:max-w-xs"/>
                </div>
              <div className="grid grid-cols-1 lg:grid-cols-2 gap-3">
                {canClients && recentClients.length > 0 && (
                  <Card>
                    <CardHeader className="px-3 py-2"><CardTitle className="flex items-center gap-2 whitespace-nowrap text-sm sm:text-base"><Users className="h-4 w-4 shrink-0 text-primary" />Clients récents</CardTitle></CardHeader>
                    <CardContent className="p-0">
                      <div className="overflow-x-auto">
                        <Table searchable={false} exportable={false}><TableHeader><TableRow className="hover:bg-transparent"><TableHead className="h-8 px-2 py-1.5">Nom</TableHead><TableHead className="h-8 px-2 py-1.5">Plantations</TableHead><TableHead className="h-8 px-2 py-1.5">Statut</TableHead></TableRow></TableHeader>
                        <TableBody>
                          {filteredRecentClients.length ? filteredRecentClients.map((c) => (
                            <TableRow key={c.id_unique}>
                              <TableCell className="px-2 py-1.5 text-xs font-medium sm:text-sm">{formatStructuredTablePersonName(c.nom,c.prenoms,c.nom_complet)}</TableCell>
                              <TableCell className="px-2 py-1.5 text-xs sm:text-sm">{c.nombre_plantations || 0}</TableCell>
                              <TableCell className="px-2 py-1.5">{(() => { const status = String(c.statut || "actif").toLowerCase(); const label = status === "actif" ? "Actif" : status === "suspendu" ? "Suspendu" : status === "archive" ? "Archivé" : status === "inactif" ? "Inactif" : status; const display = c.contrat_solde_at ? "Soldé" : label; const className = c.contrat_solde_at ? "whitespace-nowrap border-emerald-200 bg-emerald-50 text-emerald-700 hover:bg-emerald-50" : status === "actif" ? "whitespace-nowrap border-emerald-200 bg-emerald-100/70 text-emerald-800 hover:bg-emerald-100/70" : status === "en_retard" || status === "retard" ? "whitespace-nowrap border-amber-300 bg-amber-100 text-amber-900 hover:bg-amber-100" : "whitespace-nowrap"; return <Badge variant={c.contrat_solde_at || status === "actif" ? "outline" : status === "suspendu" ? "destructive" : "secondary"} className={className}>{display}</Badge>; })()}</TableCell>
                            </TableRow>
                          )) : <TableRow><TableCell colSpan={3} className="text-center py-6 text-muted-foreground">Aucun résultat pour cette recherche.</TableCell></TableRow>}
                        </TableBody></Table>
                      </div>
                    </CardContent>
                  </Card>
                )}

                {canPayments && recentPayments.length > 0 && (
                  <Card>
                    <CardHeader className="px-3 py-2"><CardTitle className="flex items-center gap-2 whitespace-nowrap text-sm sm:text-base"><CreditCard className="h-4 w-4 shrink-0 text-primary" />Paiements récents</CardTitle></CardHeader>
                    <CardContent className="p-0">
                      <div className="overflow-x-auto">
                        <Table searchable={false} exportable={false}><TableHeader><TableRow className="hover:bg-transparent"><TableHead className="h-8 px-2 py-1.5">Client</TableHead><TableHead className="h-8 px-2 py-1.5">Montant</TableHead><TableHead className="h-8 px-2 py-1.5">Mode</TableHead><TableHead className="h-8 px-2 py-1.5">Statut</TableHead></TableRow></TableHeader>
                        <TableBody>
                          {filteredRecentPayments.length ? filteredRecentPayments.map((p) => (
                            <TableRow key={p.id}>
                              <TableCell className="px-2 py-1.5 text-xs font-medium sm:text-sm">{formatTablePersonName(p.client_nom)}</TableCell>
                              <TableCell className="whitespace-nowrap px-2 py-1.5 text-xs sm:text-sm">{money(Number(p.montant_paye ?? p.montant ?? 0))}</TableCell>
                              <TableCell className="whitespace-nowrap px-2 py-1.5 text-xs">{(["content", "comptant", "cash", "espèces", "especes"].includes(String(p.mode_paiement || "").trim().toLowerCase()) ? "Cash" : p.mode_paiement || "—")}</TableCell>
                              <TableCell className="px-2 py-1.5"><Badge variant="outline" className="whitespace-nowrap border-emerald-200 bg-emerald-50 text-emerald-700 hover:bg-emerald-50">Validé</Badge></TableCell>
                            </TableRow>
                          )) : <TableRow><TableCell colSpan={4} className="text-center py-6 text-muted-foreground">Aucun résultat pour cette recherche.</TableCell></TableRow>}
                        </TableBody></Table>
                      </div>
                    </CardContent>
                  </Card>
                )}
              </div>
              </div>
              )}

              {((canPayments || canTechnical || canLeads || canClients) || (canPlantations && regional.length > 0)) && (
              <div className="rounded-xl border border-border bg-muted/20 p-2.5 sm:p-3">
                <h3 className="mb-2 text-sm font-extrabold uppercase tracking-wide">À suivre & zones</h3>
              <div className="grid grid-cols-1 lg:grid-cols-3 gap-3">
                {(canPayments || canTechnical || canLeads || canClients) && (
                  <Card className="lg:col-span-1">
                    <CardHeader><CardTitle className="flex items-center gap-2 text-base"><Bell className="h-5 w-5 text-orange-500" />À traiter</CardTitle></CardHeader>
                    <CardContent className="space-y-2">
                      {alerts.length ? alerts.map((a, i) => (
                        <Link key={i} to={a.href} className="block rounded-lg border p-3 hover:bg-muted/50">
                          <div className="flex gap-2"><AlertCircle className="mt-0.5 h-4 w-4 shrink-0 text-orange-500" /><span className="text-sm">{a.message}</span><ChevronRight className="ml-auto h-4 w-4 shrink-0" /></div>
                        </Link>
                      )) : <div className="py-5 text-center text-sm text-muted-foreground"><CheckCircle2 className="mx-auto mb-2 h-6 w-6 text-green-600" />Aucune action urgente dans votre périmètre.</div>}
                    </CardContent>
                  </Card>
                )}

                {(canClients || canPlantations) && regional.length > 0 && (
                  <Card className="lg:col-span-1">
                    <CardHeader><CardTitle className="flex items-center gap-2 text-base"><MapPin className="h-5 w-5 text-primary" />Plantations par zone</CardTitle></CardHeader>
                    <CardContent>
                      
                      {regional.length ? regional.map((r) => (
                        <div key={r.name} className="mb-3"><div className="flex justify-between text-xs"><span>{r.name}</span><span>{r.value}</span></div><Progress value={regional[0]?.value ? (r.value / regional[0].value) * 100 : 0} className="mt-1" /></div>
                      )) : <p className="text-sm text-muted-foreground">Aucune plantation dans votre périmètre.</p>}
                    </CardContent>
                  </Card>
                )}


              </div>


              </div>
              )}
              </section>
              )}
            </>
          )}

          {isClientOnly && (
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
              <Button asChild><Link to="/profil"><Users className="mr-2 h-4 w-4" />Mon profil</Link></Button>
              <Button asChild variant="outline"><Link to="/paiements"><CreditCard className="mr-2 h-4 w-4" />Mes paiements</Link></Button>
              <Button asChild variant="outline"><Link to="/plantations"><Sprout className="mr-2 h-4 w-4" />Ma plantation</Link></Button>
              <Button asChild variant="outline"><Link to="/documents"><FileCheck className="mr-2 h-4 w-4" />Mes documents</Link></Button>
            </div>
          )}

          {loading && <p className="text-center text-xs text-muted-foreground">Chargement initial des données…</p>}
        </div>
      </MainLayout>
    </ProtectedRoute>
  );
};

export default Dashboard;
