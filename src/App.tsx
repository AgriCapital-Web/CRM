import { lazy, Suspense, useEffect, type ComponentType } from "react";

import { Toaster } from "@/components/ui/toaster";
import { Toaster as Sonner } from "@/components/ui/sonner";
import { TooltipProvider } from "@/components/ui/tooltip";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { BrowserRouter, Routes, Route, Navigate, useNavigate, useLocation, useParams } from "react-router-dom";
import { AuthProvider } from "@/hooks/useAuth";
import { AppErrorBoundary } from "@/components/common/AppErrorBoundary";
import InstallPrompt from "@/components/pwa/InstallPrompt";
import RequiredPwaUpdate from "@/components/pwa/RequiredPwaUpdate";
import SeasonalCelebration from "@/components/SeasonalCelebration";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { PERMISSIONS } from "@/lib/roles";
import { usePermissions } from "@/hooks/usePermissions";
import { recoverFromLazyImportFailure } from "@/lib/lazyImportRecovery";
import { useAuth } from "@/hooks/useAuth";

const routeModuleLoaders: Array<() => Promise<{ default: ComponentType<any> }>> = [];
const lazyPage = (loader: () => Promise<{ default: ComponentType<any> }>, preload = false) => {
  const resilientLoader = async () => {
    try {
      return await loader();
    } catch (error) {
      await recoverFromLazyImportFailure(error);
      throw error;
    }
  };
  if (preload) routeModuleLoaders.push(resilientLoader);
  return lazy(resilientLoader);
};

// Précharge seulement les écrans les plus utilisés, quand le navigateur est inactif et la connexion correcte.
// Les autres écrans se chargent à la demande : démarrage plus léger, moins de données consommées.
const RouteModulePreloader = () => {
  const { user, loading } = useAuth();
  useEffect(() => {
    if (!user?.id || loading) return;
    const conn = (navigator as any).connection;
    if (conn?.saveData || /(^|-)2g$/.test(conn?.effectiveType || "")) return;
    let cancelled = false;
    const idle = (window as any).requestIdleCallback as undefined | ((cb: () => void, o?: { timeout: number }) => number);
    const run = async () => {
      if (cancelled) return;
      // Précharge en parallèle les écrans du menu principal : leur première ouverture
      // ne doit pas attendre un téléchargement séquentiel de plusieurs secondes.
      await Promise.all(routeModuleLoaders.map(loader => loader().catch(() => null)));
    };
    const handle = idle ? idle(() => { void run(); }, { timeout: 2500 }) : window.setTimeout(() => { void run(); }, 1500);
    return () => { cancelled = true; if (!idle) window.clearTimeout(handle); };
  }, [user?.id, loading]);
  return null;
};

const Index = lazyPage(() => import("./pages/Index"));
const Login = lazyPage(() => import("./pages/Login"));
const ForgotPassword = lazyPage(() => import("./pages/ForgotPassword"));
const ResetPassword = lazyPage(() => import("./pages/ResetPassword"));
const ForcePasswordChange = lazyPage(() => import("./pages/ForcePasswordChange"));
const Dashboard = lazyPage(() => import("./pages/Dashboard"), true);
const Clients = lazyPage(() => import("./pages/Clients"), true);
const ValidationDossiers = lazyPage(() => import("./pages/ValidationDossiers"));
const ClientDetail = lazyPage(() => import("./pages/ClientDetail"));
const Plantations = lazyPage(() => import("./pages/Plantations"), true);
const PlantationDetail = lazyPage(() => import("./pages/PlantationDetail"));
const GestionPaiements = lazyPage(() => import("./pages/GestionPaiements"), true);
const Finance = lazyPage(() => import("./pages/Finance"), true);
const Commissions = lazyPage(() => import("./pages/Commissions"), true);
const Portefeuilles = lazyPage(() => import("./pages/Portefeuilles"), true);
const NouvelleAcquisition = lazyPage(() => import("./pages/NouvelleAcquisition"));
const PrestationsIndependantes = lazyPage(() => import("./pages/PrestationsIndependantes"));
const Parametres = lazyPage(() => import("./pages/Parametres"), true);
const Profil = lazyPage(() => import("./pages/Profil"), true);
const HistoriqueComplet = lazyPage(() => import("./pages/HistoriqueComplet"));
const AccountRequest = lazyPage(() => import("./pages/AccountRequest"));
const Tickets = lazyPage(() => import("./pages/Tickets"), true);
const ProprietairesTerres = lazyPage(() => import("./pages/ProprietairesTerres"), true);
const ProprietaireTerreDetail = lazyPage(() => import("./pages/ProprietaireTerreDetail"));
const Parcelles = lazyPage(() => import("./pages/Parcelles"), true);
const Documents = lazyPage(() => import("./pages/Documents"));
const Contracts = lazyPage(() => import("./pages/Contracts"));
const ClientContracts = lazyPage(() => import("./pages/ClientContracts"));
const ContractVerification = lazyPage(() => import("./pages/ContractVerification"));
const DocumentShare = lazyPage(() => import("./pages/DocumentShare"));
const Leads = lazyPage(() => import("./pages/Leads"), true);
const IdentitesCentrales = lazyPage(() => import("./pages/IdentitesCentrales"));
const RelancesLeadsProspects = lazyPage(() => import("./pages/RelancesLeadsProspects"));
const SyncQueue = lazyPage(() => import("./pages/SyncQueue"), true);
const PublicLead = lazyPage(() => import("./pages/PublicLead"));
const RemunerationPublique = lazyPage(() => import("./pages/RemunerationPublique"));
const VerificationCarte = lazyPage(() => import("./pages/VerificationCarte"));
const BeneficiaireParticulier = lazyPage(() => import("./pages/BeneficiaireParticulier"));
const TechnicienTerrain = lazyPage(() => import("./pages/TechnicienTerrain"), true);
const Messagerie = lazyPage(() => import("./pages/Messagerie"), true);
const AgriCapital360 = lazyPage(() => import("./pages/AgriCapital360"), true);
const InternalMeetingRoomPage = lazyPage(() => import("./pages/InternalMeetingRoomPage"));
const AgriCapitalIntelligence = lazyPage(() => import("./pages/AgriCapitalIntelligence"));
const ExternalMeetingGuest = lazyPage(() => import("./pages/ExternalMeetingGuest"));
const NotFound = lazyPage(() => import("./pages/NotFound"));

const ClientPathRouter = () => { const { id = "" } = useParams(); if (/^\d{8,15}$/.test(id)) return <NouvelleAcquisition publicMode />; return <ProtectedRoute requiredPermission={PERMISSIONS.VIEW_CLIENTS}><ClientDetail /></ProtectedRoute>; };

const IS_CARD_VERIFICATION_HOST = typeof window !== "undefined" && window.location.hostname.toLowerCase() === "verify.agricapital.ci";

const LegacyVerificationRedirect = () => {
  const location = useLocation();
  useEffect(() => {
    window.location.replace(`https://verify.agricapital.ci${location.pathname}${location.search}${location.hash}`);
  }, [location.pathname, location.search, location.hash]);
  return null;
};

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      // Données gardées 1 minute comme « fraîches » : une navigation réaffiche aussitôt le cache
      // puis actualise discrètement en arrière-plan si nécessaire. Aucun rechargement au retour sur l'onglet.
      staleTime: 60_000,
      gcTime: 15 * 60_000,
      retry: 1,
      refetchOnMount: true,
      refetchOnWindowFocus: false,
      refetchOnReconnect: true,
    },
  },
});

const LegacyAcquisitionFallback = () => {
  const location = useLocation();
  const match = location.pathname.match(/^\/acquisition-([^/]+)\/?$/);
  if (match?.[1]) return <Navigate to={`/acquisitions/${match[1]}${location.search}`} replace />;
  return <NotFound />;
};

const DomainRouter = () => {
  return (
    <Suspense fallback={<div className="flex min-h-[45vh] items-center justify-center text-sm text-muted-foreground"><span className="animate-pulse">Chargement…</span></div>}>
      <Routes>
      {/* Page d'accueil = Login */}
      <Route path="/" element={IS_CARD_VERIFICATION_HOST ? <VerificationCarte /> : <Index />} />
      <Route path="/login" element={<Login />} />
      <Route path="/forgot-password" element={<ForgotPassword />} />
      <Route path="/reset-password" element={<ResetPassword />} />
      <Route path="/change-password-required" element={<ProtectedRoute><ForcePasswordChange /></ProtectedRoute>} />
      <Route path="/account-request" element={<Login initialAccountRequestOpen />} />
      <Route path="/client" element={<NouvelleAcquisition publicMode />} />

      {/* Formulaire public prospects */}
      <Route path="/leads/public" element={<PublicLead />} />
      <Route path="/remuneration" element={<RemunerationPublique />} />
      <Route path="/remuneration/:profile" element={<RemunerationPublique />} />
      <Route path="/rejoindre-reunion" element={<ExternalMeetingGuest />} />
      <Route path="/r/:roomId" element={<ExternalMeetingGuest />} />

      {/* Vérification publique d'une carte du personnel (QR code) */}
      {/* Le QR ouvre verify.agricapital.ci hors du périmètre PWA, directement dans le navigateur. */}
      <Route path="/verify" element={IS_CARD_VERIFICATION_HOST ? <VerificationCarte /> : <LegacyVerificationRedirect />} />
      <Route path="/verify/:code" element={IS_CARD_VERIFICATION_HOST ? <VerificationCarte /> : <LegacyVerificationRedirect />} />
      <Route path="/verification-contrat" element={<ContractVerification />} />
      <Route path="/document-partage" element={<DocumentShare />} />
      <Route path="/mes-contrats" element={<ClientContracts />} />

      {/* Routes privées : chaque route porte explicitement sa permission métier. */}
      <Route path="/dashboard" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_DASHBOARD}><Dashboard /></ProtectedRoute>} />
      <Route path="/leads" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_LEADS}><Leads view="all" /></ProtectedRoute>} />
      <Route path="/identites" element={<ProtectedRoute requiredAnyPermission={["leads.view", "prospects.view", "clients.view", "proprietaires.view"]}><IdentitesCentrales /></ProtectedRoute>} />
      <Route path="/leads-relances" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_LEADS}><RelancesLeadsProspects /></ProtectedRoute>} />
      <Route path="/prospects" element={<Navigate to="/leads" replace />} />
      <Route path="/synchronisation" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_DASHBOARD}><SyncQueue /></ProtectedRoute>} />
      <Route path="/clients" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_CLIENTS}><Clients /></ProtectedRoute>} />
      <Route path="/clients/new" element={<ProtectedRoute requiredPermission={PERMISSIONS.CREATE_ACQUISITION}><NouvelleAcquisition /></ProtectedRoute>} />
      <Route path="/client/:id" element={<ClientPathRouter />} />
      <Route path="/client/:id/historique" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_CLIENTS}><HistoriqueComplet /></ProtectedRoute>} />
      <Route path="/plantations" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PLANTATIONS}><Plantations /></ProtectedRoute>} />
      <Route path="/plantations/:id" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PLANTATIONS}><PlantationDetail /></ProtectedRoute>} />
      <Route path="/proprietaires-terres" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PROPRIETAIRES}><ProprietairesTerres /></ProtectedRoute>} />
      <Route path="/proprietaires-terres/:id" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PROPRIETAIRES}><ProprietaireTerreDetail /></ProtectedRoute>} />
      <Route path="/parcelles" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PARCELLES}><Parcelles /></ProtectedRoute>} />
      <Route path="/documents" element={<ProtectedRoute requiredPermission="documents.view"><Documents /></ProtectedRoute>} />
      <Route path="/contrats" element={<ProtectedRoute requiredAnyPermission={["documents.view", "documents.upload", "foncier.view", "foncier.manage_conventions", "clients.view", "parametres.manage_users"]}><Contracts /></ProtectedRoute>} />
      <Route path="/acquisitions" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_CLIENTS}><Clients /></ProtectedRoute>} />
      <Route path="/acquisitions/nouveau" element={<ProtectedRoute requiredPermission={PERMISSIONS.CREATE_ACQUISITION}><NouvelleAcquisition /></ProtectedRoute>} />
      <Route path="/acquisitions/validation" element={<ProtectedRoute requiredAnyPermission={["clients.validate", "acquisitions.validate", "proprietaires.validate"]}><ValidationDossiers /></ProtectedRoute>} />
      <Route path="/acquisitions/prestations-independantes" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_RAPPORTS_TECHNIQUES}><PrestationsIndependantes /></ProtectedRoute>} />
      <Route path="/nouvelle-acquisition" element={<ProtectedRoute requiredPermission={PERMISSIONS.CREATE_ACQUISITION}><NouvelleAcquisition /></ProtectedRoute>} />
      
      <Route path="/acquisition/:id" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_CLIENTS}><NouvelleAcquisition /></ProtectedRoute>} />
      <Route path="/acquisitions/:id" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_CLIENTS}><NouvelleAcquisition /></ProtectedRoute>} />
            <Route path="/beneficiaire-particulier/:id" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_CLIENTS}><BeneficiaireParticulier /></ProtectedRoute>} />
            <Route path="/beneficiaire-particulier" element={<ProtectedRoute requiredPermission={PERMISSIONS.CREATE_BENEFICIAIRE}><BeneficiaireParticulier /></ProtectedRoute>} />
      <Route path="/messagerie" element={<Messagerie />} />
      <Route path="/mail" element={<ProtectedRoute requiredPermission="mail_professionnel.view"><AgriCapital360 standaloneModule="mail" /></ProtectedRoute>} />
      <Route path="/agenda" element={<ProtectedRoute><AgriCapital360 standaloneModule="activities" /></ProtectedRoute>} />
      <Route path="/visio" element={<ProtectedRoute><AgriCapital360 standaloneModule="activities" /></ProtectedRoute>} />
      <Route path="/reunions" element={<ProtectedRoute><AgriCapital360 standaloneModule="activities" /></ProtectedRoute>} />
      <Route path="/messages" element={<ProtectedRoute requiredPermission="messagerie.view"><AgriCapital360 standaloneModule="messages" /></ProtectedRoute>} />
      <Route path="/organisation" element={<ProtectedRoute><AgriCapital360 standaloneModule="organisation" /></ProtectedRoute>} />
      <Route path="/rh" element={<ProtectedRoute requiredAnyPermission={["messagerie.view", "hr.view", "hr.manage_staff_records", "hr.manage_absences", "system.manage_hr"]}><AgriCapital360 standaloneModule="rh" /></ProtectedRoute>} />
      <Route path="/workspace" element={<ProtectedRoute requiredPermission="documents.view"><AgriCapital360 standaloneModule="documents" /></ProtectedRoute>} />
      <Route path="/drive" element={<ProtectedRoute requiredPermission="documents.view"><AgriCapital360 standaloneModule="documents" /></ProtectedRoute>} />
      <Route path="/budgets" element={<ProtectedRoute requiredPermission="finance.view"><AgriCapital360 standaloneModule="budgets" /></ProtectedRoute>} />
      <Route path="/intelligence" element={<ProtectedRoute requiredPermission="decision_center.view"><AgriCapital360 standaloneModule="intelligence" /></ProtectedRoute>} />
      <Route path="/reunion/:roomId" element={<ProtectedRoute><InternalMeetingRoomPage /></ProtectedRoute>} />
      <Route path="/agricapital-360" element={<ProtectedRoute><AgriCapital360 /></ProtectedRoute>} />
      {/* /intelligence is served through the protected AgriCapital 360 full-page module route above. */}
      <Route path="/espace-travail" element={<ProtectedRoute><Navigate to="/organisation" replace /></ProtectedRoute>} />
      <Route path="/espace-travail-360" element={<ProtectedRoute><Navigate to="/organisation" replace /></ProtectedRoute>} />
      <Route path="/espace-rh-360" element={<ProtectedRoute requiredAnyPermission={["messagerie.view", "hr.view", "hr.manage_staff_records", "hr.manage_absences", "system.manage_hr"]}><Navigate to="/rh" replace /></ProtectedRoute>} />
      <Route path="/profil" element={<ProtectedRoute><Profil /></ProtectedRoute>} />
      
      {/* Paiements */}
      <Route path="/paiements" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PAIEMENTS}><GestionPaiements /></ProtectedRoute>} />
            
      {/* Redirections vers Paramètres */}
                                    
            
      {/* Rapports */}
      <Route path="/finance" element={<ProtectedRoute requiredAnyPermission={["finance.view", "finance.payroll", "finance.expenses", "finance.manage_accounting", "finance.manage"]}><Finance /></ProtectedRoute>} />
      <Route path="/planification-budgetaire" element={<ProtectedRoute requiredPermission="finance.view"><Navigate to="/budgets" replace /></ProtectedRoute>} />
      <Route path="/finance/historique" element={<ProtectedRoute requiredPermission="finance.manage"><Navigate to="/finance?tab=historique" replace /></ProtectedRoute>} />
      <Route path="/finance/analytique" element={<ProtectedRoute requiredPermission="finance.view"><Navigate to="/finance?tab=analytique" replace /></ProtectedRoute>} />
      <Route path="/terrain" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_RAPPORTS_TECHNIQUES}><TechnicienTerrain /></ProtectedRoute>} />
      
      {/* Finances */}
      <Route path="/commissions" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_COMMISSIONS}><Commissions /></ProtectedRoute>} />
      <Route path="/portefeuilles" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PORTEFEUILLES}><Portefeuilles /></ProtectedRoute>} />
      
      {/* Support */}
      <Route path="/support" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_TICKETS}><Tickets /></ProtectedRoute>} />
                    
      {/* Admin */}
      <Route path="/parametres" element={<ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PARAMETRES}><Parametres /></ProtectedRoute>} />

      {/* 404 */}
      <Route path="*" element={<LegacyAcquisitionFallback />} />
      </Routes>
    </Suspense>
  );
};

const App = () => (
  <QueryClientProvider client={queryClient}>
    <AuthProvider>
      <RouteModulePreloader />
      <TooltipProvider>
        <Toaster />
        <Sonner />
        <AppErrorBoundary>
          <BrowserRouter>
            {!IS_CARD_VERIFICATION_HOST && <InstallPrompt />}
            {!IS_CARD_VERIFICATION_HOST && <RequiredPwaUpdate />}
            {!IS_CARD_VERIFICATION_HOST && <SeasonalCelebration />}
            <DomainRouter />
          </BrowserRouter>
        </AppErrorBoundary>
      </TooltipProvider>
    </AuthProvider>
  </QueryClientProvider>
);

export default App;
