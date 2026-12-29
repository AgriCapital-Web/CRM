import { ReactNode, useEffect, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useLocation } from "react-router-dom";
import { useAuth } from "@/hooks/useAuth";
import { PERMISSIONS, ROLE_SHORT_LABELS } from "@/lib/roles";
import { usePermissions } from "@/hooks/usePermissions";
import { Button } from "@/components/ui/button";
import { Sheet, SheetContent, SheetTrigger } from "@/components/ui/sheet";
import { NotificationCenter } from "@/components/common/NotificationCenter";
import InspirationTicker from "@/components/common/InspirationTicker";
import IncomingCallOverlay from "@/components/workspace/IncomingCallOverlay";
import IncomingMeetingInviteOverlay from "@/components/workspace/IncomingMeetingInviteOverlay";
import { Avatar, AvatarFallback, AvatarImage } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import AIAssistant from "@/components/ai/AIAssistant";
import { cn, formatStructuredPersonName } from "@/lib/utils";
import logoAgriCapital from "@/assets/logo-agricapital-v2.png";
import { useOfflineSync } from "@/hooks/useOfflineSync";
import { useSignedUrl } from "@/hooks/useSignedUrl";
import { invalidateOnlineReadCacheForPath } from "@/lib/offlineHttp";
import { APP_BUILD_VERSION } from "@/lib/appVersion";
import {
  LayoutDashboard, Users, Sprout, CreditCard, LogOut, Menu, Receipt, History, Pin, PinOff,
  BarChart3, Ticket, Wallet, FileText, Settings, UserCircle, Wifi, WifiOff, RefreshCw, Signal,
  LandPlot, Layers, Target, CloudUpload, MessageSquare, Download, RotateCw
} from "lucide-react";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";

interface MainLayoutProps { children: ReactNode; immersive?: boolean; }

const MainLayout = ({ children, immersive = false }: MainLayoutProps) => {
  const { signOut, profile, userRoles } = useAuth();
  const { can } = usePermissions();
  const navigate = useNavigate();
  const location = useLocation();
  const queryClient = useQueryClient();
  const refreshCurrentPage = () => { invalidateOnlineReadCacheForPath(location.pathname); void queryClient.refetchQueries({ type: "active" }); };
  const [open, setOpen] = useState(false);
  const [connectionTime] = useState(new Date().toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" }));
  const [sidebarPinned, setSidebarPinned] = useState(() => {
    try { return window.localStorage.getItem("agricapital-main-sidebar-pinned") === "true"; }
    catch { return false; }
  });
  useEffect(() => {
    try { window.localStorage.setItem("agricapital-main-sidebar-pinned", String(sidebarPinned)); }
    catch { /* Le CRM reste utilisable si le stockage local est désactivé. */ }
  }, [sidebarPinned]);
  useEffect(() => {
    const root = document.documentElement;
    root.style.setProperty("--app-sidebar-w", sidebarPinned ? "16rem" : "4rem");
    return () => { root.style.removeProperty("--app-sidebar-w"); };
  }, [sidebarPinned]);
  useEffect(() => {
    document.body.classList.add("agricapital-has-sidebar");
    const previousRestoration = window.history.scrollRestoration;
    window.history.scrollRestoration = "manual";
    return () => {
      document.body.classList.remove("agricapital-has-sidebar");
      window.history.scrollRestoration = previousRestoration;
    };
  }, []);
  useEffect(() => {
    window.scrollTo({ top: 0, left: 0, behavior: "auto" });
  }, [location.pathname]);
  const { isOnline, isSyncing, syncNow, pendingCount, pendingFiles, networkQuality } = useOfflineSync();
  const queueCount = pendingCount + pendingFiles;
  const photoUrl = useSignedUrl('photos-profils', profile?.photo_url);
  const profileFirstName = String(profile?.prenoms || "").trim().split(/\s+/).filter(Boolean).slice(-1)[0] || "";
  const profileLastName = String(profile?.nom || "").trim();
  const profileDisplayName = [profileFirstName, profileLastName].filter(Boolean).join(" ") || formatStructuredPersonName(profile?.nom, profile?.prenoms) || "Utilisateur";
  const profileGivenName = profileFirstName || (profileLastName ? "" : profileDisplayName);

  const menuItems = [
    { icon: LayoutDashboard, label: "Tableau de bord", path: "/dashboard", permission: PERMISSIONS.VIEW_DASHBOARD },
    { icon: Users, label: "Leads & prospect", path: "/leads", permission: PERMISSIONS.VIEW_LEADS },
    { icon: Users, label: "Acquisitions / Clients", path: "/acquisitions", permission: PERMISSIONS.VIEW_CLIENTS },
    { icon: MessageSquare, label: "Messagerie clients", path: "/messagerie", permission: "messagerie.view" as any },
    { icon: LandPlot, label: "Convention foncière", path: "/proprietaires-terres", permission: PERMISSIONS.VIEW_PROPRIETAIRES },
    { icon: LandPlot, label: "Parcelles", path: "/parcelles", permission: PERMISSIONS.VIEW_PARCELLES },
    { icon: Sprout, label: "Plantations", path: "/plantations", permission: PERMISSIONS.VIEW_PLANTATIONS },
    { icon: Sprout, label: "Opérations techniques", path: "/terrain", permission: PERMISSIONS.VIEW_RAPPORTS_TECHNIQUES },
    { icon: Wallet, label: can("finance.view") || can("finance.expenses") || can("finance.manage_accounting") || can("finance.manage") ? "Finance & Comptabilité" : "Paie", path: "/finance", permission: "finance.view" as any },
    
    { icon: CreditCard, label: "Paiements", path: "/paiements", permission: PERMISSIONS.VIEW_PAIEMENTS },
    { icon: Wallet, label: "Rémunérations", path: can(PERMISSIONS.VIEW_COMMISSIONS) ? "/commissions" : "/portefeuilles" },
    { icon: Users, label: "Équipes", path: "/parametres?tab=equipes", permission: PERMISSIONS.VIEW_PARAMETRES },
    { icon: Ticket, label: "Support", path: "/support", permission: PERMISSIONS.VIEW_TICKETS },
    { icon: Layers, label: "AgriCapital 360", path: "/agricapital-360" },
    { icon: CloudUpload, label: "Synchronisation", path: "/synchronisation", permission: PERMISSIONS.VIEW_DASHBOARD },
  ];

  const visibleMenuItems = menuItems.filter(item => item.path === "/finance"
    ? (can("finance.view") || can("finance.payroll") || can("finance.expenses") || can("finance.manage_accounting") || can("finance.manage"))
    : item.path === "/commissions" || item.path === "/portefeuilles"
      ? (can(PERMISSIONS.VIEW_COMMISSIONS) || can(PERMISSIONS.VIEW_PORTEFEUILLES))
      : item.path === "/demandes-depenses" ? profile?.type_compte === "interne" : !item.permission || can(item.permission));
  const navigationGroups = [
    { label: "PILOTAGE", items: visibleMenuItems.filter(item => ["/dashboard", "/agricapital-360"].includes(item.path)) },
    { label: "DÉVELOPPEMENT & CLIENTS", items: visibleMenuItems.filter(item => ["/leads", "/acquisitions", "/messagerie"].includes(item.path)) },
    { label: "FONCIER & AGRICULTURE", items: visibleMenuItems.filter(item => ["/proprietaires-terres", "/parcelles", "/plantations", "/terrain"].includes(item.path)) },
    { label: "FINANCES", items: visibleMenuItems.filter(item => ["/finance", "/demandes-depenses", "/paiements", "/commissions", "/portefeuilles"].includes(item.path)) },
    { label: "ORGANISATION", items: visibleMenuItems.filter(item => ["/parametres?tab=equipes", "/support", "/synchronisation"].includes(item.path)) },
  ].filter(group => group.items.length > 0);
  const handleLogout = async () => { await signOut(); navigate("/"); };
  const getInitials = (name: string) => name?.split(' ').map(n => n[0]).join('').toUpperCase().slice(0, 2) || 'AG';

  const NetworkIndicator = ({ compact = false }: { compact?: boolean }) => {
    if (!isOnline) return <span className="flex items-center gap-1 text-xs font-semibold text-destructive"><WifiOff className="h-3.5 w-3.5" /> {!compact && 'Hors ligne'}</span>;
    if (networkQuality === 'slow') return <span className="flex items-center gap-1 text-xs font-semibold text-accent"><Signal className="h-3.5 w-3.5" /> {!compact && 'Réseau lent'}</span>;
    return <span className={cn("flex items-center gap-1 text-xs font-semibold", compact ? "text-primary" : "text-primary-foreground")}><Wifi className="h-3.5 w-3.5" /> {!compact && 'En ligne'}</span>;
  };

  const AndroidDownloads = () => (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button variant="ghost" size="icon" className="h-9 w-9 text-accent hover:bg-accent/10 hover:text-accent" title="Télécharger les applications Android" aria-label="Télécharger les applications Android">
          <Download className="h-5 w-5 stroke-[2.8]" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-64">
        {userRoles.includes("pdg") ? (
          <>
            <DropdownMenuItem disabled>APK AgriCapital 360 — non disponible</DropdownMenuItem>
            <DropdownMenuItem disabled>AAB AgriCapital 360 — non disponible</DropdownMenuItem>
            <DropdownMenuItem disabled>APK AgriCapital Client — non disponible</DropdownMenuItem>
            <DropdownMenuItem disabled>AAB AgriCapital Client — non disponible</DropdownMenuItem>
          </>
        ) : (
          <DropdownMenuItem disabled>APK AgriCapital 360 — non disponible</DropdownMenuItem>
        )}
        <div className="px-2 py-2 text-xs text-muted-foreground">Les fichiers signés seront activés dès leur publication.</div>
      </DropdownMenuContent>
    </DropdownMenu>
  );
  const SidebarContent = ({ compact = false }: { compact?: boolean }) => (
    <div
      className="flex h-dvh min-h-0 flex-col overflow-hidden bg-[#00643C] text-primary-foreground shadow-xl"
      onWheelCapture={(event) => {
        if (event.deltaY === 0) return;
        const scrollArea = event.currentTarget.querySelector<HTMLElement>("[data-sidebar-scroll]");
        if (!scrollArea) return;
        event.preventDefault();
        scrollArea.scrollTop += event.deltaY;
      }}
    >
      <div className={cn("shrink-0 border-b border-primary-foreground/10 bg-white/95 backdrop-blur", compact ? "px-1 py-2" : "px-4 py-3")}>
        <button onClick={() => navigate('/dashboard')} className="flex w-full items-center justify-center" aria-label="Tableau de bord AgriCapital">
          {compact ? <Sprout className="h-7 w-7 text-[#00643C]"/> : <img src={logoAgriCapital} alt="Logo officiel AgriCapital" className="w-full max-w-[220px] h-auto object-contain" />}
          <span className="sr-only">AgriCapital 360 — La plateforme métier intelligente d’AgriCapital</span>
        </button>
        <div className={cn("mt-2 flex items-center", compact ? "justify-center" : "relative justify-center")}>
          {!compact && <p className="w-full min-w-0 max-w-full whitespace-nowrap px-0 pr-8 text-center text-[9px] font-medium leading-none tracking-tight text-muted-foreground">La plateforme métier intelligente d’AgriCapital.</p>}
          <Button type="button" size="icon" variant="ghost" className={cn("h-7 w-7 shrink-0 text-[#00643C] hover:bg-[#00643C]/10", !compact && "absolute right-0 top-1/2 -translate-y-1/2")} title={compact ? "Épingler le menu" : "Désépingler le menu"} aria-label={compact ? "Épingler le menu" : "Désépingler le menu"} onClick={() => setSidebarPinned(value => !value)}>{compact ? <Pin className="h-4 w-4"/> : <PinOff className="h-4 w-4"/>}</Button>
        </div>
      </div>

      <nav data-sidebar-scroll aria-label="Navigation principale" className="pointer-events-auto flex min-h-0 flex-1 flex-col gap-0 overflow-x-hidden overflow-y-auto overscroll-y-contain touch-pan-y px-2 py-1 [scrollbar-width:thin] [-webkit-overflow-scrolling:touch]">
        {visibleMenuItems.length === 0 && (
          <div className="rounded-md bg-primary-foreground/10 px-3 py-4 text-xs text-primary-foreground/90">
            Aucun rôle attribué à votre compte. Contactez un administrateur ou reconnectez-vous.
            <Button variant="secondary" size="sm" className="mt-3 w-full" onClick={handleLogout}>Se reconnecter</Button>
          </div>
        )}
        {navigationGroups.map((group) => (
          <div key={group.label} className="mb-1">
            {!compact && <p className="px-2 pb-0 pt-2 text-[9px] font-bold tracking-[0.16em] text-[#E89C31]/90">{group.label}</p>}
            {group.items.map((item) => {
              const active = location.pathname === item.path.split("?")[0];
              return (
                <div key={item.path} className="w-full shrink-0">
                  <Button asChild variant="ghost" className={cn(
                    "h-8 w-full min-w-0 gap-2 rounded-md px-2 mb-0 text-primary-foreground/75 hover:bg-[#E89C31]/15 hover:text-white transition-colors", compact ? "justify-center px-0" : "justify-start",
                    active && "bg-[#E89C31] text-[#123B2A] font-semibold shadow-sm hover:bg-[#E89C31] hover:text-[#123B2A]"
                  )} title={item.label}>
                    <Link to={item.path} onClick={() => { if (open) setOpen(false); }} aria-current={active ? "page" : undefined} className={cn("flex h-8 w-full min-w-0 items-center gap-2", compact && "justify-center")} aria-label={item.label}>
                      <item.icon className="h-[18px] w-[18px] flex-shrink-0" />
                      {!compact && <span className="min-w-0 flex-1 truncate whitespace-nowrap text-left text-sm font-medium">{item.label}</span>}
                    </Link>
                  </Button>
                </div>
              );
            })}
          </div>
        ))}
      </nav>

      <div className="shrink-0 border-t border-primary-foreground/10 p-3">
        {!compact && <div className="mb-2 rounded-md bg-primary-foreground/10 px-3 py-2">
          <div className="flex items-center justify-between gap-2">
            <NetworkIndicator />
            {queueCount > 0 && (
              <button type="button" onClick={() => { navigate("/synchronisation"); setOpen(false); }} title="Voir les opérations et pièces jointes en attente" aria-label={`${queueCount} élément(s) en attente de synchronisation`} className="rounded focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">
                <Badge className="bg-accent text-accent-foreground">{queueCount}</Badge>
              </button>
            )}
          </div>
        </div>}
        <div className={cn("space-y-0", compact && "flex flex-col items-center")}>
          <Button variant="ghost" title="Mon Espace" className={cn("!h-8 w-full gap-2 rounded-md px-2 text-white/85 hover:bg-[#E89C31]/15 hover:text-white", compact ? "justify-center px-0" : "justify-start", location.pathname === "/profil" && "bg-[#E89C31]/20 text-white")} onClick={() => { navigate("/profil"); setOpen(false); }}>
            <UserCircle className="h-4 w-4 shrink-0" />{!compact && <span className="text-sm font-medium">Mon Espace</span>}
          </Button>
          {can("parametres.view") && (
            <Button variant="ghost" title="Paramètres" className={cn("!h-8 w-full gap-2 rounded-md px-2 text-primary-foreground/80 hover:bg-primary-foreground/10 hover:text-primary-foreground", compact ? "justify-center px-0" : "justify-start", location.pathname === "/parametres" && "bg-[#E89C31]/20 text-white")} onClick={() => { navigate("/parametres"); setOpen(false); }}>
              <Settings className="h-4 w-4 shrink-0" />{!compact && <span className="text-sm font-medium">Paramètres</span>}
            </Button>
          )}
          <Button variant="ghost" title="Déconnexion" className={cn("!h-8 w-full gap-2 rounded-md px-2 text-primary-foreground/80 hover:bg-destructive hover:text-destructive-foreground", compact ? "justify-center px-0" : "justify-start")} onClick={handleLogout}>
            <LogOut className="h-4 w-4 shrink-0" />{!compact && <span className="text-sm font-medium">Déconnexion</span>}
          </Button>
        </div>
        {!compact && <p className="mt-2 px-2 text-center text-[9px] font-medium tracking-wide text-white/55">AgriCapital 360 · Version {APP_BUILD_VERSION}</p>}
      </div>
    </div>
  );

  return (
    <div className={cn("flex min-h-screen min-w-0 bg-muted/35", immersive && "h-dvh overflow-hidden")}>
      <aside className={cn("fixed inset-y-0 left-0 z-[60] hidden h-dvh flex-shrink-0 overflow-hidden pointer-events-auto transition-[width] duration-200 md:flex", sidebarPinned ? "w-64" : "w-16")}><SidebarContent compact={!sidebarPinned} /></aside>

      <Sheet open={open} onOpenChange={setOpen}>
        <div className="fixed left-0 right-0 top-0 z-40 flex h-[7.25rem] flex-col justify-center gap-1 border-b-2 border-[#176B45] bg-background/95 px-3 py-1 backdrop-blur md:hidden">
          <div className="flex min-w-0 items-start justify-between gap-1.5">
            <div className="flex min-w-0 items-center gap-1">
              <SheetTrigger asChild><Button variant="outline" size="icon" className="h-7 w-7 shrink-0"><Menu className="h-4 w-4" /></Button></SheetTrigger>
              <NotificationCenter />
              <Button variant="outline" size="icon" className="h-7 w-7 shrink-0" onClick={refreshCurrentPage} title="Actualiser les données de cette page" aria-label="Actualiser les données de cette page"><RotateCw className="h-4 w-4" /></Button>
              <NetworkIndicator compact />
              <AndroidDownloads />
              {can("tickets.create") && <Button variant="outline" size="icon" className="h-7 w-7 shrink-0" onClick={() => navigate("/support?create=1")} title="Créer un ticket" aria-label="Créer un ticket"><Ticket className="h-4 w-4" /></Button>}
            </div>
            <div className="flex min-w-0 shrink-0 flex-col items-end leading-none">
              <div className="flex items-center gap-1.5">
                <Avatar className="h-8 w-8 shrink-0 cursor-pointer" role="button" tabIndex={0} aria-label="Ouvrir mon espace" onClick={() => navigate('/profil')} onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); navigate('/profil'); } }}><AvatarImage src={photoUrl || ''} /><AvatarFallback className="bg-primary text-primary-foreground text-[10px]">{getInitials(profileDisplayName)}</AvatarFallback></Avatar>
                <span className="whitespace-nowrap text-[10px] font-semibold text-muted-foreground">Connecté à {connectionTime}</span>
              </div>
              <p className="mt-1 flex max-w-[min(58vw,230px)] items-baseline justify-end gap-1 whitespace-nowrap text-right text-[12px] leading-none text-[#036E35]"><span className="min-w-0 truncate font-black">{profileGivenName}{profileLastName ? ` ${profileLastName.toLocaleUpperCase("fr-FR")}` : ""}</span><span className="shrink-0 text-[9px] font-medium text-muted-foreground">• {(ROLE_SHORT_LABELS[userRoles[0]] || userRoles[0]) || "Compte actif"}</span></p>
            </div>
          </div>
          <InspirationTicker compact />
        </div>
        <SheetContent side="left" className="z-[60] h-[100dvh] max-h-[100dvh] w-72 overflow-hidden p-0 pointer-events-auto"><SidebarContent /></SheetContent>
      </Sheet>

      <IncomingCallOverlay />
      <IncomingMeetingInviteOverlay />
      <main className={cn("min-w-0 flex-1 overflow-x-clip pt-[7.25rem] md:pt-0 bg-muted/20", sidebarPinned ? "md:ml-64" : "md:ml-16", immersive && "flex min-h-0 flex-col overflow-hidden")}>
        <header className="sticky top-0 z-30 hidden h-[6.25rem] shrink-0 flex-col items-stretch justify-center gap-1 border-b-2 border-[#176B45] bg-background/80 px-2 py-1 sm:px-3 backdrop-blur-xl shadow-sm md:flex">
          <div className="ml-auto flex min-w-0 items-center gap-2">
            <NotificationCenter />
            <Button variant="outline" size="icon" className="h-8 w-8 shrink-0" onClick={refreshCurrentPage} title="Actualiser les données de cette page" aria-label="Actualiser les données de cette page"><RotateCw className="h-4 w-4" /></Button>
            <NetworkIndicator compact />
            <AndroidDownloads />
            {can("tickets.create") && <Button variant="outline" size="icon" className="h-8 w-8 shrink-0" onClick={() => navigate("/support?create=1")} title="Créer un ticket" aria-label="Créer un ticket"><Ticket className="h-4 w-4" /></Button>}
            {queueCount > 0 && <button type="button" onClick={() => navigate("/synchronisation")} title="Voir les opérations et pièces jointes en attente" aria-label={String(queueCount)+" élément(s) en attente de synchronisation"} className="rounded focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"><Badge variant="outline" className="border-accent text-accent">{queueCount} en attente</Badge></button>}
            <Button variant="outline" size="icon" className="h-8 w-8 shrink-0" onClick={syncNow} disabled={isSyncing || !isOnline} title="Synchroniser"><RefreshCw className={cn("h-4 w-4", isSyncing && "animate-spin")} /></Button>
            <div className="flex min-w-0 max-w-[230px] shrink-0 flex-col items-end leading-none">
              <div className="flex items-center gap-2">
                <Avatar className="h-8 w-8 shrink-0 cursor-pointer" role="button" tabIndex={0} aria-label="Ouvrir mon profil" onClick={() => navigate('/profil')} onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); navigate('/profil'); } }}><AvatarImage src={photoUrl || ''} /><AvatarFallback className="bg-primary text-primary-foreground text-sm">{getInitials(profileDisplayName)}</AvatarFallback></Avatar>
                <span className="whitespace-nowrap text-[11px] font-semibold text-muted-foreground">Connecté à {connectionTime}</span>
              </div>
              <p className="mt-1 flex max-w-[min(30vw,320px)] items-baseline justify-end gap-1 whitespace-nowrap text-right text-[15px] leading-none text-[#036E35]"><span className="min-w-0 truncate font-black">{profileGivenName}{profileLastName ? ` ${profileLastName.toLocaleUpperCase("fr-FR")}` : ""}</span><span className="shrink-0 text-[10px] font-medium text-muted-foreground">• {(ROLE_SHORT_LABELS[userRoles[0]] || userRoles[0]) || "Compte actif"}</span></p>
            </div>
          </div>
          <InspirationTicker compact />
        </header>
        <div className={cn("crm-main-content min-w-0 w-full max-w-none mx-auto", immersive ? "flex min-h-0 flex-1 flex-col overflow-hidden" : "px-2 py-3 sm:px-3 sm:py-4 lg:px-4 lg:py-5")}>{children}</div>
      </main>


      <AIAssistant mode="staff" context={`Utilisateur: ${formatStructuredPersonName(profile?.nom, profile?.prenoms)}; rôles: ${userRoles.join(", ") || "N/A"}; département: ${profile?.departement || "non défini"}; équipe principale: ${profile?.equipe_id || "non définie"}; relation RH: ${profile?.relation_rh || "non définie"}`} />
    </div>
  );
};

export default MainLayout;
