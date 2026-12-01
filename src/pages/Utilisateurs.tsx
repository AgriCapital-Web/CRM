import { useState, useEffect } from "react";
import { useResponsivePageSize } from "@/hooks/useResponsivePageSize";
import ResponsiveTablePagination from "@/components/common/ResponsiveTablePagination";
import { formatUserShortName, formatTablePersonName, formatStructuredPersonName } from "@/lib/utils";
import { supabase } from "@/integrations/supabase/client";
import { useRealtime } from "@/hooks/useRealtime";
import { useToast } from "@/hooks/use-toast";
import ContactLauncher from "@/components/common/ContactLauncher";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Badge } from "@/components/ui/badge";
import { 
  DropdownMenu, 
  DropdownMenuContent, 
  DropdownMenuItem, 
  DropdownMenuTrigger 
} from "@/components/ui/dropdown-menu";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Users, Plus, Search, Edit, Shield, MoreHorizontal, UserCheck, UserX, KeyRound, AtSign, Trash2, Eye, EyeOff } from "lucide-react";
import UtilisateurFormNew from "@/components/forms/UtilisateurFormNew";
import { GenderAvatar } from "@/components/common/GenderAvatar";
import { getSafeErrorMessage } from "@/lib/safeError";
import { usePermissions } from "@/hooks/usePermissions";
import { useAppRoles } from "@/hooks/useReferentiels";

const normalizePermissionSearch = (value: unknown) => String(value ?? "")
  .normalize("NFD")
  .replace(/[\u0300-\u036f]/g, "")
  .toLocaleLowerCase("fr")
  .trim();

const displayStaffName = (profile: any) => profile?.nom || profile?.prenoms ? formatStructuredPersonName(profile.nom, profile.prenoms) : formatUserShortName(profile?.nom_complet || "Utilisateur");

const Utilisateurs = () => {
  const [utilisateurs, setUtilisateurs] = useState<any[]>([]);
  const [filteredUsers, setFilteredUsers] = useState<any[]>([]);
  const [totalUsers, setTotalUsers] = useState(0);
  const [search, setSearch] = useState("");
  const [page, setPage] = useState(1);
  const pageSize = useResponsivePageSize();
  const [selectedUser, setSelectedUser] = useState<any>(null);
  const [viewUser, setViewUser] = useState<any>(null);
  const [viewPhotoUrl, setViewPhotoUrl] = useState<string>("");
  const [dialogOpen, setDialogOpen] = useState(false);
  const [adminAction, setAdminAction] = useState<null | "roles" | "password" | "username" | "permissions">(null);
  const [permissionCatalog, setPermissionCatalog] = useState<any[]>([]);
  const [permissionOverrides, setPermissionOverrides] = useState<Record<string, string>>({});
  const [permissionSearch, setPermissionSearch] = useState("");
  const [adminTarget, setAdminTarget] = useState<any>(null);
  const [selectedRoles, setSelectedRoles] = useState<string[]>([]);
  const [primaryRole, setPrimaryRole] = useState<string>("");
  const [newPassword, setNewPassword] = useState("");
  const [showAdminPassword, setShowAdminPassword] = useState(false);
  const [newUsername, setNewUsername] = useState("");
  const [busy, setBusy] = useState(false);
  const [deleteTarget, setDeleteTarget] = useState<any>(null);
  const { can, capabilities } = usePermissions();
  const { toast } = useToast();
  const { roles: appRoles } = useAppRoles();
  const canCreateUsers = can("utilisateurs.create");
  const canUpdateUsers = can("utilisateurs.update");
  const canManageRoles = can("roles.manage_permissions");
  const canResetPasswords = can("utilisateurs.reset_password");
  const canDeleteUsers = can("utilisateurs.delete");
  const permissionSearchTerms = normalizePermissionSearch(permissionSearch).split(/\s+/).filter(Boolean);
  const filteredPermissionCatalog = permissionCatalog.filter((permission: any) => {
    const searchable = normalizePermissionSearch([
      permission.libelle,
      permission.code,
      permission.module,
      permission.description,
      permission.categorie,
    ].filter(Boolean).join(" "));
    return permissionSearchTerms.every((term) => searchable.includes(term));
  });

  const fetchUtilisateurs = async () => {
    try {
      const term = search.trim();
      let query = (supabase as any)
        .from("v_internal_users")
        .select("*", { count: "exact" })
        .order("created_at", { ascending: false })
        // Les fiches clients ne sont pas des comptes utilisateurs : seuls les profils avec email de connexion sont listés.
        .not("email", "is", null)
        .neq("type_compte", "client_portail")
        .range((page - 1) * pageSize, page * pageSize - 1);

      if (term) {
        const safe = term.replace(/[,%()]/g, " ");
        query = query.or(`nom_complet.ilike.%${safe}%,email.ilike.%${safe}%,username.ilike.%${safe}%`);
      }

      const { data: profiles, error: profilesError, count } = await query;
      if (profilesError) throw profilesError;

      const userIds = (profiles || []).map((profile: any) => profile.user_id).filter(Boolean);
      let roles: any[] = [];
      let accountRequests: any[] = [];
      if (userIds.length) {
        const [{ data: roleData, error: rolesError }, { data: requestData, error: requestError }] = await Promise.all([
          (supabase as any).from("user_roles").select("*").in("user_id", userIds),
          (supabase as any).from("account_requests").select("auth_user_id,role_souhaite,poste_souhaite,statut").in("auth_user_id", userIds),
        ]);
        if (rolesError) throw rolesError;
        if (requestError) throw requestError;
        roles = roleData || [];
        accountRequests = requestData || [];
      }

      const profilesWithRoles = (profiles || []).map((profile: any) => {
        const profileRoles = roles.filter((role: any) => role.user_id === profile.user_id);
        const request = accountRequests.find((item: any) => item.auth_user_id === profile.user_id && item.statut === "en_attente");
        return {
          ...profile,
          user_roles: profileRoles,
          requested_role: request?.role_souhaite || null,
          requested_poste: request?.poste_souhaite || null,
          account_request_pending: Boolean(request && profileRoles.length === 0),
        };
      });

      setUtilisateurs(profilesWithRoles);
      setFilteredUsers(profilesWithRoles);
      setTotalUsers(count || 0);
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    }
  };

  useEffect(() => {
    void fetchUtilisateurs();
  }, [page, pageSize, search]);

  useEffect(() => {
    setPage(1);
  }, [search, pageSize]);

  useEffect(() => {
    let cancelled = false;
    const loadPhoto = async () => {
      if (!viewUser?.photo_url) { setViewPhotoUrl(""); return; }
      if (/^(https?:|data:)/.test(viewUser.photo_url)) { setViewPhotoUrl(viewUser.photo_url); return; }
      const photoBucket = String(viewUser.photo_url).startsWith("pending/") ? "account-request-photos" : "photos-profils";
      const { data } = await supabase.storage.from(photoBucket).createSignedUrl(viewUser.photo_url, 3600);
      if (!cancelled) setViewPhotoUrl(data?.signedUrl || "");
    };
    void loadPhoto();
    return () => { cancelled = true; };
  }, [viewUser?.photo_url]);

  useRealtime({ table: "profiles", onChange: fetchUtilisateurs });
  useRealtime({ table: "user_roles", onChange: fetchUtilisateurs });

  const getRoles = (user: any) => {
    return user.user_roles?.map((r: any) => r.role) || [];
  };

  // Le rôle affiché est exactement celui marqué principal en base.
  // Les rôles secondaires restent attribués et leurs permissions restent complémentaires.
  const getHighestRole = (user: any) =>
    user.user_roles?.find((r: any) => r.is_primary === true)?.role || null;

  const openAdminAction = async (user: any, action: "roles" | "password" | "username" | "permissions") => {
    setAdminTarget(user);
    setAdminAction(action);
    const assignedRoles = getRoles(user);
    setSelectedRoles(assignedRoles);
    setPrimaryRole(user.user_roles?.find((r: any) => r.is_primary)?.role || assignedRoles[0] || "");
    setNewPassword("");
    setShowAdminPassword(false);
    setNewUsername(user.username || "");
    if (action === "permissions") {
      if (!capabilities.globalAdmin) {
        toast({ variant: "destructive", title: "Accès refusé", description: "Seule la Direction générale peut modifier les permissions individuelles." });
        setAdminAction(null);
        return;
      }
      try {
        const [{ data: catalog, error: catalogError }, { data: overrides, error: overridesError }] = await Promise.all([
          (supabase as any).from("app_permissions").select("code,module,action,libelle,description").eq("actif", true).order("module").order("code"),
          (supabase as any).from("user_permission_overrides").select("permission_code,effect").eq("user_id", user.user_id),
        ]);
        if (catalogError) throw catalogError;
        if (overridesError) throw overridesError;
        setPermissionCatalog(catalog || []);
        setPermissionOverrides(Object.fromEntries((overrides || []).map((item: any) => [item.permission_code, item.effect])));
      } catch (error: any) {
        setAdminAction(null);
        toast({ variant: "destructive", title: "Chargement impossible", description: getSafeErrorMessage(error) });
      }
    }
  };

  const runAdminAction = async () => {
    if (!adminTarget || !adminAction) return;
    if (adminAction === "roles" && !adminTarget.user_id && !["M", "F"].includes(String(adminTarget.genre || ""))) {
      toast({ variant: "destructive", title: "Genre requis", description: "Modifiez d’abord la fiche utilisateur pour renseigner le genre avant de créer son compte de connexion." });
      return;
    }
    if ((adminAction === "password" || adminAction === "username") && !adminTarget.user_id) {
      toast({ variant: "destructive", title: "Compte de connexion requis", description: "Ce profil doit d'abord être rattaché à son compte Auth." });
      return;
    }
    setBusy(true);
    try {
      if (adminAction === "permissions") {
        if (!capabilities.globalAdmin || !adminTarget.user_id) throw new Error("Modification réservée au PDG et au DG pour un compte Auth existant.");
        for (const permission of permissionCatalog) {
          const effect = permissionOverrides[permission.code] || "inherit";
          const { error } = await supabase.rpc("crm_set_user_permission_override", {
            _target_user_id: adminTarget.user_id,
            _permission_code: permission.code,
            _effect: effect,
            _reason: "Ajustement individuel par la Direction générale",
          });
          if (error) throw error;
        }
        toast({ title: "Permissions individuelles enregistrées", description: "Les autorisations propres à cet utilisateur sont appliquées sans modifier son rôle." });
        setAdminAction(null);
        setAdminTarget(null);
        return;
      }

      if (adminAction === "roles" && !adminTarget.user_id) {
        const { data: created, error: createError } = await supabase.functions.invoke("admin-manage-user", {
          body: {
            action: "create_user",
            username: adminTarget.username || String(adminTarget.email || "").split("@")[0],
            email: adminTarget.email,
            nom_complet: adminTarget.nom_complet,
            genre: adminTarget.genre || null,
            telephone: adminTarget.telephone || null,
            telephone_indicatif: adminTarget.telephone_indicatif || null,
            telephone_local: adminTarget.telephone_local || null,
            whatsapp: adminTarget.whatsapp || null,
            whatsapp_indicatif: adminTarget.whatsapp_indicatif || null,
            whatsapp_local: adminTarget.whatsapp_local || null,
            departement: adminTarget.departement || null,
            relation_rh: adminTarget.relation_rh || "Employé",
            taux_commission: adminTarget.taux_commission || null,
            district_id: adminTarget.district_id || null,
            region_id: adminTarget.region_id || null,
            equipe_id: adminTarget.equipe_id || null,
            photo_url: adminTarget.photo_url || null,
            roles: selectedRoles,
            primary_role: primaryRole || selectedRoles[0],
          },
        });
        let payload: any = created;
        if (createError && typeof (createError as any).context?.json === "function") {
          try { payload = await (createError as any).context.json(); } catch { /* réponse non JSON */ }
        }
        if (createError || !payload?.success || !payload?.user_id) {
          throw new Error(payload?.error || createError?.message || "Création du compte impossible.");
        }
        toast({
          title: "Compte créé et rôle attribué",
          description: `Mot de passe initial : ${payload.temp_password || "communiqué par l\u2019administrateur"}. Changement obligatoire à la première connexion.`,
          duration: 20000,
        });
        setAdminAction(null);
        setAdminTarget(null);
        fetchUtilisateurs();
        return;
      }

      const body: any = { user_id: adminTarget.user_id };
      if (adminAction === "roles") { body.action = "set_roles"; body.roles = selectedRoles; body.primary_role = primaryRole; }
      if (adminAction === "password") { body.action = "set_password"; body.password = newPassword; }
      if (adminAction === "username") { body.action = "set_username"; body.username = newUsername; }

      const { data, error } = await supabase.functions.invoke("admin-manage-user", { body });
      let payload: any = data;
      if (error && typeof (error as any).context?.json === "function") {
        try { payload = await (error as any).context.json(); } catch { /* non JSON */ }
      }
      if (payload?.error || (error && !payload?.success)) {
        throw new Error(`${payload?.error || error?.message} (étape : ${payload?.step || "inconnue"})`);
      }

      toast({
        title: "Modification appliquée",
        description: adminAction === "roles"
          ? `Rôles : ${(payload?.roles || selectedRoles).join(", ")}`
          : adminAction === "password"
            ? "Mot de passe administrateur enregistré. L’utilisateur devra le modifier à sa prochaine connexion."
            : `Identifiant : ${payload?.username || newUsername}`,
      });
      setAdminAction(null);
      setAdminTarget(null);
      fetchUtilisateurs();
    } catch (e: any) {
      toast({ variant: "destructive", title: "Erreur", description: adminAction === "password" ? (e?.message || getSafeErrorMessage(e)) : getSafeErrorMessage(e) });
    } finally {
      setBusy(false);
    }
  };

  const handleStatusChange = async (profileId: string, newStatus: boolean) => {
    try {
      const target = utilisateurs.find((item) => item.id === profileId);
      const authUserId = target?.user_id || target?.id;
      if (!authUserId) throw new Error("Ce profil n'est pas relié à un compte utilisateur.");

      const { data, error } = await supabase.functions.invoke("admin-manage-user", {
        body: { action: "set_active", user_id: authUserId, actif: newStatus },
      });
      let payload: any = data;
      if (error && typeof (error as any).context?.json === "function") {
        try { payload = await (error as any).context.json(); } catch { /* réponse non JSON */ }
      }
      if (error || !payload?.success) {
        throw new Error(payload?.error || error?.message || "La modification du statut n'a pas été confirmée.");
      }

      // Ne jamais afficher « Succès » sans relire la valeur persistée côté serveur.
      if (payload.actif !== newStatus) {
        throw new Error("Le serveur n'a pas confirmé le nouveau statut du compte.");
      }
      toast({
        title: "Succès",
        description: `Utilisateur ${newStatus ? "activé" : "suspendu"} et statut confirmé.`,
      });
      await fetchUtilisateurs();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Modification non confirmée", description: getSafeErrorMessage(error) });
    }
  };

  const deleteUser = async () => {
    if (!deleteTarget) return;
    setBusy(true);
    try {
      const { data, error } = await supabase.functions.invoke("admin-manage-user", { body: { action: "delete_user", user_id: deleteTarget.user_id || deleteTarget.id } });
      if (error || data?.error) throw new Error(data?.error || error?.message);
      toast({ title: "Utilisateur supprimé définitivement" });
      setDeleteTarget(null);
      fetchUtilisateurs();
    } catch (e: any) {
      toast({ variant: "destructive", title: "Suppression impossible", description: getSafeErrorMessage(e) });
    } finally { setBusy(false); }
  };

  return (
    <div className="w-full min-w-0 space-y-4 sm:space-y-5">
      <div className="flex min-w-0 flex-wrap items-center justify-between gap-2">
        <div className="flex min-w-0 items-center gap-2 sm:gap-3">
          <Shield className="h-6 w-6 shrink-0 text-primary sm:h-7 sm:w-7" />
          <div>
            <h1 className="text-lg font-bold leading-tight sm:text-2xl">Gestion des utilisateurs</h1>
            <p className="text-xs text-muted-foreground sm:text-sm">{totalUsers} utilisateur(s)</p>
          </div>
        </div>
        <Dialog open={dialogOpen} onOpenChange={setDialogOpen}>
          <DialogTrigger asChild>
            <Button
              onClick={() => setSelectedUser(null)}
              className="h-9 w-9 shrink-0 p-0 sm:h-9 sm:w-auto sm:px-3"
              title="Nouvel utilisateur"
              aria-label="Nouvel utilisateur"
            >
              <Plus className="h-5 w-5 sm:mr-2" />
              <span className="hidden sm:inline">Nouvel utilisateur</span>
            </Button>
          </DialogTrigger>
          <DialogContent className="w-[calc(100vw-0.75rem)] max-w-5xl max-h-[96dvh] overflow-y-auto p-3 sm:p-4">
            <DialogHeader>
              <DialogTitle>
                {selectedUser ? "Modifier l'Utilisateur" : "Créer un Utilisateur"}
              </DialogTitle>
            </DialogHeader>
            <UtilisateurFormNew
              utilisateur={selectedUser}
              onSuccess={() => {
                setDialogOpen(false);
                setSelectedUser(null);
                fetchUtilisateurs();
              }}
              onCancel={() => setDialogOpen(false)}
            />
          </DialogContent>
        </Dialog>
      </div>

      <Card>
        <CardHeader>
          <div className="flex items-center gap-2 mt-4">
            <Search className="h-4 w-4 text-muted-foreground" />
            <Input
              placeholder="Rechercher par nom ou email..."
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="max-w-md"
            />
          </div>
        </CardHeader>
        <CardContent>
          <div className="w-full max-w-full overflow-x-auto">
          <Table searchable={false} paginate={false} toolbarTitle="Liste des utilisateurs" exportFileName="liste-utilisateurs" className="responsive-data-table">
            <TableHeader>
              <TableRow>
                <TableHead>Nom complet</TableHead>
                <TableHead>E-mail</TableHead>
                <TableHead>Téléphone</TableHead>
                <TableHead>Rôle principal</TableHead>
                <TableHead>Statut</TableHead>
                <TableHead>Actions</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {filteredUsers.map((user) => (
                <TableRow key={user.id} role="button" tabIndex={0} aria-label={`Ouvrir la fiche utilisateur ${user.nom_complet || ""}`} onClick={() => setViewUser(user)} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); setViewUser(user); } }} className="cursor-pointer hover:bg-muted/60 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                  <TableCell className="font-medium whitespace-nowrap">{formatTablePersonName(user.nom_complet)}</TableCell>
                  <TableCell className="whitespace-nowrap">{user.email || "—"}</TableCell>
                  <TableCell className="whitespace-nowrap" onClick={(event) => event.stopPropagation()}><ContactLauncher phone={user.telephone} email={user.email} name={formatTablePersonName(user.nom_complet) || user.email || "Utilisateur"} kind="staff" status={user.statut || user.status || ""}/></TableCell>
                  <TableCell>
                    {getHighestRole(user) ? (
                      <Badge variant="outline" className="whitespace-nowrap text-xs">
                        {appRoles.find((item) => item.code === getHighestRole(user))?.nom || String(getHighestRole(user) ?? "").replace(/_/g, " ")}
                      </Badge>
                    ) : user.account_request_pending && user.requested_role ? (
                      <div className="flex flex-col items-start gap-1">
                        <Badge variant="outline" className="whitespace-nowrap text-xs">
                          Demandé : {appRoles.find((item) => item.code === user.requested_role)?.nom || String(user.requested_role).replace(/_/g, " ")}
                        </Badge>
                        <span className="text-xs text-muted-foreground">En attente de validation</span>
                      </div>
                    ) : (
                      <Badge variant="destructive" className="text-xs">Aucun rôle</Badge>
                    )}
                  </TableCell>
                  <TableCell>
                    <Badge className={user.actif ? "bg-green-500" : "bg-red-500"}>
                      {user.actif ? "Actif" : "Inactif"}
                    </Badge>
                  </TableCell>
                  <TableCell onClick={(event) => event.stopPropagation()}>
                    <DropdownMenu>
                      <DropdownMenuTrigger asChild>
                        <Button variant="ghost" size="sm">
                          <MoreHorizontal className="h-4 w-4" />
                        </Button>
                      </DropdownMenuTrigger>
                      <DropdownMenuContent align="end">
                        <DropdownMenuItem onClick={() => setViewUser(user)}>
                          <Eye className="h-4 w-4 mr-2" />
                          Voir la fiche
                        </DropdownMenuItem>
                        {canUpdateUsers && <DropdownMenuItem onClick={() => {
                          setSelectedUser(user);
                          setDialogOpen(true);
                        }}>
                          <Edit className="h-4 w-4 mr-2" />
                          Modifier
                        </DropdownMenuItem>}
                        {((!user.user_id && canCreateUsers) || (Boolean(user.user_id) && canManageRoles)) && <DropdownMenuItem onClick={() => openAdminAction(user, "roles")}>
                          <Shield className="h-4 w-4 mr-2" />
                          Gérer les rôles
                        </DropdownMenuItem>}
                        {capabilities.globalAdmin && Boolean(user.user_id) && <DropdownMenuItem onClick={() => void openAdminAction(user, "permissions")}>
                          <Shield className="h-4 w-4 mr-2" />Permissions individuelles
                        </DropdownMenuItem>}
                        {canResetPasswords && <DropdownMenuItem onClick={() => openAdminAction(user, "password")}>
                          <KeyRound className="h-4 w-4 mr-2" />
                          Changer le mot de passe
                        </DropdownMenuItem>}
                        {canUpdateUsers && <DropdownMenuItem onClick={() => openAdminAction(user, "username")}>
                          <AtSign className="h-4 w-4 mr-2" />
                          Changer l'identifiant
                        </DropdownMenuItem>}
                        {canDeleteUsers && <DropdownMenuItem className="text-destructive" onClick={() => setDeleteTarget(user)}>
                          <Trash2 className="h-4 w-4 mr-2" />Supprimer définitivement
                        </DropdownMenuItem>}
                        {(canUpdateUsers || canDeleteUsers) && (
                          user.actif ? (
                            <DropdownMenuItem onClick={() => handleStatusChange(user.id, false)} className="text-orange-600">
                              <UserX className="h-4 w-4 mr-2" />
                              Suspendre
                            </DropdownMenuItem>
                          ) : (
                            <DropdownMenuItem onClick={() => handleStatusChange(user.id, true)} className="text-green-600">
                              <UserCheck className="h-4 w-4 mr-2" />
                              Activer
                            </DropdownMenuItem>
                          )
                        )}
                      </DropdownMenuContent>
                    </DropdownMenu>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
          </div>
          <ResponsiveTablePagination page={page} pageSize={pageSize} total={totalUsers} onPageChange={setPage} />
        </CardContent>
      </Card>

      <Dialog open={!!viewUser} onOpenChange={(o) => !o && setViewUser(null)}>
        <DialogContent className="w-[calc(100vw-1rem)] max-w-2xl max-h-[90dvh] overflow-y-auto p-4 sm:p-6">
          <DialogHeader><DialogTitle>Fiche utilisateur — {displayStaffName(viewUser)}</DialogTitle></DialogHeader>
          {viewUser ? (
            <div className="grid grid-cols-1 sm:grid-cols-[140px_1fr] gap-6">
              <div className="flex justify-center">
                <GenderAvatar src={viewPhotoUrl} gender={viewUser.genre} alt={displayStaffName(viewUser)} className="h-32 w-32 rounded-2xl border" />
              </div>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-sm">
                <div><span className="text-muted-foreground">Nom</span><p className="font-medium">{displayStaffName(viewUser)}</p></div>
                <div><span className="text-muted-foreground">Genre</span><p className="font-medium">{viewUser.genre === "F" ? "Féminin (F)" : viewUser.genre === "M" ? "Masculin (M)" : "Non renseigné"}</p></div>
                <div><span className="text-muted-foreground">E-mail</span><p className="font-medium break-all">{viewUser.email || "—"}</p></div>
                <div><span className="text-muted-foreground">Téléphone</span><p><ContactLauncher phone={viewUser.telephone} email={viewUser.email} name={viewUser.full_name || viewUser.nom_complet || viewUser.email || "Utilisateur"} kind="staff" status={viewUser.statut || viewUser.status || ""}/></p></div>
                <div><span className="text-muted-foreground">Relation RH</span><p>{viewUser.relation_rh || "—"}</p></div>
                <div><span className="text-muted-foreground">Département</span><p>{viewUser.departement || "—"}</p></div>
                <div><span className="text-muted-foreground">Équipe</span><p>{viewUser.equipe_id || "—"}</p></div>
              </div>
            </div>
          ) : null}
        </DialogContent>
      </Dialog>

      <Dialog open={!!adminAction} onOpenChange={(o) => !o && setAdminAction(null)}>
        <DialogContent className="w-[calc(100vw-1rem)] max-w-lg max-h-[90dvh] overflow-y-auto p-4 sm:p-6">
          <DialogHeader>
            <DialogTitle>
              {adminAction === "roles" && `Rôles de ${displayStaffName(adminTarget)}`}
              {adminAction === "password" && `Nouveau mot de passe — ${formatUserShortName(adminTarget?.nom_complet)}`}
              {adminAction === "username" && `Identifiant — ${formatUserShortName(adminTarget?.nom_complet)}`}
              {adminAction === "permissions" && `Permissions individuelles — ${formatUserShortName(adminTarget?.nom_complet)}`}
            </DialogTitle>
          </DialogHeader>

          {adminAction === "roles" && (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
              {appRoles.map((r) => (
                <div key={r.code} className="rounded border p-2">
                  <label className="flex items-center gap-2 text-sm cursor-pointer">
                    <Checkbox checked={selectedRoles.includes(r.code)} onCheckedChange={(c) => {
                      if (c) { setSelectedRoles((prev) => prev.includes(r.code) ? prev : [...prev, r.code]); if (!primaryRole) setPrimaryRole(r.code); }
                      else { setSelectedRoles((prev) => prev.filter((x) => x !== r.code)); if (primaryRole === r.code) setPrimaryRole(selectedRoles.find((x) => x !== r.code) || ""); }
                    }} />
                    <span>{r.nom}</span>
                  </label>
                  {selectedRoles.includes(r.code) && <label className="mt-2 flex items-center gap-2 border-t pt-2 pl-1 text-xs text-muted-foreground cursor-pointer">
                    <Checkbox checked={primaryRole === r.code} onCheckedChange={(c) => c && setPrimaryRole(r.code)} />
                    <span>Rôle principal</span>
                  </label>}
                </div>
              ))}
            </div>
          )}

          {adminAction === "permissions" && (
            <div className="space-y-3">
              <p className="text-xs text-muted-foreground">« Hériter du rôle » conserve les droits du ou des rôles attribués. Une autorisation individuelle peut accorder ou retirer un accès sans modifier ces rôles.</p>
              <div className="relative">
                <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
                <Input
                  value={permissionSearch}
                  onChange={(event) => setPermissionSearch(event.target.value)}
                  placeholder="Rechercher par rôle, permission, module ou mot-clé…"
                  aria-label="Rechercher une permission individuelle"
                  className="pl-9"
                />
              </div>
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>{filteredPermissionCatalog.length} permission(s) trouvée(s)</span>
                {permissionSearch && <button type="button" className="font-medium text-primary hover:underline" onClick={() => setPermissionSearch("")}>Effacer la recherche</button>}
              </div>
              <div className="max-h-[48dvh] space-y-2 overflow-y-auto pr-1">
              {filteredPermissionCatalog.map((permission: any) => (
                <div key={permission.code} className="grid grid-cols-[minmax(0,1fr)_150px] items-center gap-2 rounded-md border p-2">
                  <div className="min-w-0">
                    <p className="text-sm font-medium">{permission.libelle || permission.code}</p>
                    <p className="truncate text-xs text-muted-foreground">{permission.module} · {permission.code}</p>
                  </div>
                  <select
                    className="h-9 w-full rounded-md border bg-background px-2 text-xs"
                    value={permissionOverrides[permission.code] || "inherit"}
                    onChange={(event) => setPermissionOverrides((current) => ({ ...current, [permission.code]: event.target.value }))}
                  >
                    <option value="inherit">Hériter du rôle</option>
                    <option value="allow">Autoriser</option>
                    <option value="deny">Retirer l'accès</option>
                  </select>
                </div>
              ))}
              {filteredPermissionCatalog.length === 0 && (
                <div className="rounded-md border border-dashed p-5 text-center text-sm text-muted-foreground">
                  Aucune permission ne correspond à « {permissionSearch} ».
                </div>
              )}
              </div>
            </div>
          )}

          {adminAction === "password" && (
            <div className="space-y-2">
              <Label>Nouveau mot de passe (choix libre)</Label>
              <div className="relative">
                <Input type={showAdminPassword ? "text" : "password"} autoComplete="new-password" value={newPassword} onChange={(e) => setNewPassword(e.target.value)} placeholder="Saisir librement le mot de passe choisi par le PDG" className="pr-11" autoCapitalize="none" autoCorrect="off" spellCheck={false} />
                <Button type="button" variant="ghost" size="icon" className="absolute right-1 top-1 h-8 w-8" onClick={() => setShowAdminPassword((visible) => !visible)} aria-label={showAdminPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"} title={showAdminPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"}>
                  {showAdminPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
                </Button>
              </div>
              <p className="text-xs text-muted-foreground">Champ libre : aucun contrôle de longueur ni de composition ajouté par le formulaire. L’utilisateur devra le modifier à sa prochaine connexion.</p>
            </div>
          )}

          {adminAction === "username" && (
            <div className="space-y-2">
              <Label>Identifiant de connexion</Label>
              <Input value={newUsername} onChange={(e) => setNewUsername(e.target.value)} />
            </div>
          )}

          <div className="flex justify-end gap-2">
            <Button variant="outline" onClick={() => setAdminAction(null)}>Annuler</Button>
            <Button onClick={runAdminAction} disabled={busy}>{busy ? "..." : "Enregistrer"}</Button>
          </div>
        </DialogContent>
      </Dialog>
      <Dialog open={!!deleteTarget} onOpenChange={(open) => !open && setDeleteTarget(null)}>
        <DialogContent>
          <DialogHeader><DialogTitle>Supprimer définitivement cet utilisateur ?</DialogTitle></DialogHeader>
          <p className="text-sm text-muted-foreground">Le compte Auth, le profil, ses rôles et sa demande de compte seront supprimés. Cette action est irréversible.</p>
          <div className="flex justify-end gap-2"><Button variant="outline" onClick={() => setDeleteTarget(null)}>Annuler</Button><Button variant="destructive" onClick={deleteUser} disabled={busy}>Supprimer</Button></div>
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default Utilisateurs;
