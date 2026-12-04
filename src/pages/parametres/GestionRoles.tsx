import { useEffect, useMemo, useState } from "react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Badge } from "@/components/ui/badge";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
  DialogFooter,
} from "@/components/ui/dialog";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Checkbox } from "@/components/ui/checkbox";
import { Shield, Users, Plus, Loader2, Pencil, Trash2, ShieldCheck, Database } from "lucide-react";
import { useToast } from "@/hooks/use-toast";
import { supabase } from "@/integrations/supabase/client";
import { getSafeErrorMessage } from "@/lib/safeError";
import { useAppRoles, useDepartementsEntreprise } from "@/hooks/useReferentiels";
import { useRolePermissionMatrix, usePermissions } from "@/hooks/usePermissions";
import { PERMISSION_CATALOG, PERMISSION_CODES, PermissionDef } from "@/lib/permissions";
import { ROLES as APP_ROLES, RoleDefinition, roleLabel } from "@/lib/roles";
import { logAdminAction } from "@/lib/audit";
import ConfirmDialog from "@/components/common/ConfirmDialog";
import TableSearchInput from "@/components/common/TableSearchInput";

const emptyRole = {
  code: "",
  nom: "",
  court: "",
  description: "",
  niveau: 5,
  niveau_label: "Opérationnel",
};

const GestionRoles = () => {
  const { toast } = useToast();
  const { can } = usePermissions();
  const { roles, reload: reloadRoles, fromDatabase: rolesFromDb } = useAppRoles();
  const { matrix, reload: reloadMatrix, fromDatabase: matrixFromDb } = useRolePermissionMatrix();
  const { departements } = useDepartementsEntreprise();

  const [profiles, setProfiles] = useState<any[]>([]);
  const [futureRoles, setFutureRoles] = useState<Array<RoleDefinition & { actif: boolean }>>([]);
  const [userRoles, setUserRoles] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);

  const [assignDialogOpen, setAssignDialogOpen] = useState(false);
  const [selectedProfile, setSelectedProfile] = useState<string>("");
  const [selectedRole, setSelectedRole] = useState<string>("");
  const [selectedPrimaryRole, setSelectedPrimaryRole] = useState(true);

  const [roleDialogOpen, setRoleDialogOpen] = useState(false);
  const [roleDraft, setRoleDraft] = useState<any>(emptyRole);
  const [editingCode, setEditingCode] = useState<string | null>(null);

  const [permDialogRole, setPermDialogRole] = useState<RoleDefinition | null>(null);
  const [permDraft, setPermDraft] = useState<string[]>([]);
  const [customPermissions, setCustomPermissions] = useState<any[]>([]);
  const [permissionDialogOpen, setPermissionDialogOpen] = useState(false);
  const [permissionDraft, setPermissionDraft] = useState({ code: "", module: "", action: "", libelle: "", description: "" });

  const [roleToDelete, setRoleToDelete] = useState<RoleDefinition | null>(null);
  const [userRoleToRemove, setUserRoleToRemove] = useState<any>(null);
  const [tableSearch, setTableSearch] = useState("");
  const canManageRoles = can("roles.manage_permissions") && rolesFromDb && matrixFromDb;
  const canViewUsers = can("utilisateurs.view");
  const canCreateUsers = can("utilisateurs.create");
  const canCreateRole = can("roles.create") && rolesFromDb;
  const canUpdateRole = can("roles.update") && rolesFromDb;
  const permissionGroups = useMemo(() => {
    // Défense contre les lignes personnalisées incomplètes en base : une seule
    // permission mal formée ne doit jamais faire planter toute la page Rôles.
    const activeRows = Array.isArray(customPermissions) ? customPermissions.filter((p) => p && p.actif !== false && typeof p.code === "string") : [];
    const activeCodes = new Set(activeRows.map((p) => p.code));
    const custom = activeRows
      .filter((p) => !PERMISSION_CODES.includes(p.code) && typeof p.module === "string" && typeof p.action === "string" && typeof p.libelle === "string")
      .map((p) => ({ code: p.code, module: p.module, action: p.action, libelle: p.libelle }));
    const all: PermissionDef[] = [...PERMISSION_CATALOG.filter((permission) => activeCodes.has(permission.code)), ...custom];
    return all.reduce<Record<string, PermissionDef[]>>((acc, permission) => {
      if (!permission || !permission.module || !permission.code) return acc;
      (acc[permission.module] ||= []).push(permission);
      return acc;
    }, {});
  }, [customPermissions]);

  const fetchData = async () => {
    setLoading(true);
    try {
      const profileQuery = async () => {
        if (!canViewUsers) return { data: [], error: null };
        const allProfiles: any[] = [];
        const pageSize = 1000;
        for (let from = 0; ; from += pageSize) {
          const { data, error } = await (supabase as any).from("profiles")
            .select("id, user_id, nom_complet, email, username, telephone, telephone_indicatif, telephone_local, whatsapp, whatsapp_indicatif, whatsapp_local, photo_url, actif, departement, relation_rh, district_id, region_id, equipe_id, type_compte")
            .eq("actif", true).eq("type_compte", "interne").order("nom_complet").range(from, from + pageSize - 1);
          if (error) return { data: null, error };
          allProfiles.push(...(data || []));
          if (!data || data.length < pageSize) break;
        }
        return { data: allProfiles, error: null };
      };
      const [{ data: profilesData, error: profilesError }, { data: rolesData, error: rolesError }, { data: permissionData, error: permissionError }, { data: futureRolesData, error: futureRolesError }] = await Promise.all([
        profileQuery(),
        supabase.from("user_roles").select("*"),
        (supabase as any).from("app_permissions").select("*").eq("actif", true).order("module").order("code"),
        (supabase as any).from("app_roles").select("*").order("niveau").order("nom"),
      ]);
      if (profilesError) throw profilesError;
      if (rolesError) throw rolesError;
      if (permissionError) throw permissionError;
      if (futureRolesError) throw futureRolesError;
      setProfiles((profilesData || []).filter((profile: any) => profile.type_compte === "interne"));
      setUserRoles(rolesData || []);
      setCustomPermissions(permissionData || []);
      const assignedRoleCodes = new Set((rolesData || []).map((assignment: any) => assignment.role));
      setFutureRoles((futureRolesData || []).filter((r: any) => !assignedRoleCodes.has(r.code)).map((r: any) => ({ code:r.code, nom:r.nom, court:r.court, description:r.description, niveau:r.niveau, niveauLabel:r.niveau_label, couleur:"bg-muted text-muted-foreground", actif:r.actif !== false })));
    } catch (error: any) {
      console.error("[GestionRoles] chargement impossible", error);
      setProfiles([]); setUserRoles([]);
      toast({ variant: "destructive", title: "Erreur de chargement", description: getSafeErrorMessage(error) });
    } finally { setLoading(false); }
  };

  useEffect(() => {
    void fetchData();
    // fetchData is scoped to this component; the profile query must rerun when user visibility permission resolves.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [canViewUsers]);

  const getUserRoles = (profileId: string) => {
    const profile = profiles.find((p) => p.id === profileId);
    const uid = profile?.user_id;
    return userRoles.filter((ur) => ur.user_id === uid).sort((a, b) => Number(Boolean(b.is_primary)) - Number(Boolean(a.is_primary)));
  };

  const selectedProfileRecord = profiles.find((p) => p.id === selectedProfile);
  const selectedProfilePrimaryRole = selectedProfileRecord?.user_id
    ? userRoles.find((ur) => ur.user_id === selectedProfileRecord.user_id && ur.is_primary === true) || null
    : null;
  const selectedProfileHasPrimary = Boolean(selectedProfilePrimaryRole);
  const selectedRoleIsCurrentPrimary = Boolean(selectedProfilePrimaryRole && selectedProfilePrimaryRole.role === selectedRole);

  /** Utilisateurs dont le rôle n'appartient pas au catalogue officiel en base */
  const divergences = useMemo(() => {
    const officiels = roles.map((r) => r.code);
    return userRoles
      .filter((ur) => !officiels.includes(ur.role))
      .map((ur) => {
        const profile = profiles.find((p) => p.user_id === ur.user_id);
        return {
          ...ur,
          nom: profile?.nom_complet || profile?.email || ur.user_id,
          suggestion: ur.role,
        };
      });
  }, [userRoles, roles, profiles]);

  const filteredProfiles = useMemo(() => profiles.filter((p) => JSON.stringify(p).toLowerCase().includes(tableSearch.trim().toLowerCase())), [profiles, tableSearch]);
  const filteredUserRoles = useMemo(() => userRoles.filter((r) => JSON.stringify(r).toLowerCase().includes(tableSearch.trim().toLowerCase())), [userRoles, tableSearch]);
  const filteredRoles = useMemo(() => roles.filter((r) => JSON.stringify(r).toLowerCase().includes(tableSearch.trim().toLowerCase())), [roles, tableSearch]);
  const sansRole = useMemo(
    () => profiles.filter((p) => getUserRoles(p.id).length === 0),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [profiles, userRoles],
  );

  // ---------- Attribution des rôles ----------
  const handleAssignRole = async () => {
    if (!selectedProfile || !selectedRole) {
      toast({ variant: "destructive", title: "Erreur", description: "Sélectionnez un utilisateur et un rôle" });
      return;
    }
    setSaving(true);
    try {
      const profile = profiles.find((p) => p.id === selectedProfile);
      if (!profile) throw new Error("Personnel introuvable");

      const existingRows = profile.user_id
        ? userRoles.filter((ur) => ur.user_id === profile.user_id)
        : [];
      const existingCodes = existingRows.map((ur) => ur.role);
      const currentPrimary = existingRows.find((ur) => ur.is_primary === true) || null;
      let uid = profile.user_id as string | null;

      if (!uid) {
        const tempPassword = crypto.randomUUID().replace(/-/g, "").slice(0, 16) + "Aa!";
        const { data: created, error: createError } = await supabase.functions.invoke("admin-manage-user", {
          body: {
            action: "create_user",
            username: profile.username || String(profile.email || "").split("@")[0],
            email: profile.email,
            password: tempPassword,
            nom_complet: profile.nom_complet,
            telephone: profile.telephone || null,
            telephone_indicatif: profile.telephone_indicatif || null,
            telephone_local: profile.telephone_local || null,
            whatsapp: profile.whatsapp || null,
            whatsapp_indicatif: profile.whatsapp_indicatif || null,
            whatsapp_local: profile.whatsapp_local || null,
            departement: profile.departement || null,
            relation_rh: profile.relation_rh || null,
            district_id: profile.district_id || null,
            region_id: profile.region_id || null,
            equipe_id: profile.equipe_id || null,
            photo_url: profile.photo_url || null,
            roles: [selectedRole],
            primary_role: selectedRole,
          },
        });
        if (createError || !created?.success) {
          throw new Error(created?.error || createError?.message || "Création du compte impossible");
        }
        uid = created.user_id;
        await logAdminAction({
          action: "ATTRIBUTION_ROLE",
          entite: "user_roles",
          cible_user_id: uid,
          cible_libelle: profile.nom_complet,
          nouvelle_valeur: { roles: [selectedRole], primary_role: selectedRole },
        });
        toast({
          title: "Compte créé et rôle attribué",
          description: created.temp_password
            ? `Mot de passe provisoire : ${created.temp_password}`
            : "Le compte utilisateur a été créé.",
          duration: 15000,
        });
      } else {
        let nextRoles = [...existingCodes];
        let primaryRole = currentPrimary?.role || selectedRole;
        if (existingCodes.includes(selectedRole)) {
          if (selectedPrimaryRole) {
            primaryRole = selectedRole;
          } else {
            if (currentPrimary?.role !== selectedRole) {
              throw new Error("Ce rôle est déjà attribué à cet utilisateur.");
            }
            const alternativePrimary = existingCodes.find((role) => role !== selectedRole);
            if (!alternativePrimary) {
              throw new Error("Un compte doit conserver un rôle principal. Attribuez d’abord un autre rôle.");
            }
            primaryRole = alternativePrimary;
          }
        } else {
          nextRoles = [...nextRoles, selectedRole];
          primaryRole = selectedPrimaryRole ? selectedRole : (currentPrimary?.role || selectedRole);
        }

        const { data: updated, error: updateError } = await supabase.functions.invoke("admin-manage-user", {
          body: {
            action: "set_roles",
            user_id: uid,
            roles: nextRoles,
            primary_role: primaryRole,
          },
        });
        if (updateError || !updated?.success) {
          throw new Error(updated?.error || updateError?.message || "Mise à jour des rôles impossible");
        }

        await logAdminAction({
          action: "ATTRIBUTION_ROLE",
          entite: "user_roles",
          cible_user_id: uid,
          cible_libelle: profile.nom_complet,
          ancienne_valeur: { roles: existingCodes, primary_role: currentPrimary?.role || null },
          nouvelle_valeur: { roles: nextRoles, primary_role: primaryRole },
        });
        toast({
          title: "Rôles mis à jour",
          description: `Rôle principal : ${roles.find((r) => r.code === primaryRole)?.nom || primaryRole}.`,
        });
      }

      setAssignDialogOpen(false);
      setSelectedProfile("");
      setSelectedRole("");
      setSelectedPrimaryRole(true);
      await fetchData();
    } catch (error: any) {
      console.error("[GestionRoles] attribution du rôle impossible", error);
      toast({
        variant: "destructive",
        title: "Attribution impossible",
        description: error?.message || getSafeErrorMessage(error),
      });
    } finally {
      setSaving(false);
    }
  };

  const confirmRemoveRole = async () => {
    if (!userRoleToRemove) return;
    setSaving(true);
    try {
      const remainingRoles = userRoles
        .filter((role) => role.user_id === userRoleToRemove.user_id && role.role !== userRoleToRemove.role)
        .map((role) => role.role);
      if (remainingRoles.length === 0) {
        throw new Error("Un compte doit conserver au moins un rôle. Utilisez la gestion des utilisateurs pour désactiver le compte si nécessaire.");
      }
      const currentPrimary = userRoles.find((role) => role.user_id === userRoleToRemove.user_id && role.is_primary === true);
      const primaryRole = userRoleToRemove.is_primary
        ? remainingRoles[0]
        : (currentPrimary?.role && remainingRoles.includes(currentPrimary.role) ? currentPrimary.role : remainingRoles[0]);

      const { data: updated, error } = await supabase.functions.invoke("admin-manage-user", {
        body: {
          action: "set_roles",
          user_id: userRoleToRemove.user_id,
          roles: remainingRoles,
          primary_role: primaryRole,
        },
      });
      if (error || !updated?.success) throw new Error(updated?.error || error?.message || "Retrait du rôle impossible");

      await logAdminAction({
        action: "RETRAIT_ROLE",
        entite: "user_roles",
        cible_user_id: userRoleToRemove.user_id,
        ancienne_valeur: { role: userRoleToRemove.role, is_primary: userRoleToRemove.is_primary },
        nouvelle_valeur: { roles: remainingRoles, primary_role: primaryRole },
      });
      toast({ title: "Succès", description: "Rôle retiré" });
      setUserRoleToRemove(null);
      await fetchData();
    } catch (error: any) {
      console.error("[GestionRoles] retrait du rôle impossible", error);
      toast({
        variant: "destructive",
        title: "Retrait impossible",
        description: error?.message || getSafeErrorMessage(error),
      });
    } finally {
      setSaving(false);
    }
  };

  // ---------- CRUD des rôles ----------
  const openCreateRole = () => {
    setRoleDraft(emptyRole);
    setEditingCode(null);
    setRoleDialogOpen(true);
  };

  const openEditRole = (role: RoleDefinition) => {
    setRoleDraft({
      code: role.code,
      nom: role.nom,
      court: role.court,
      description: role.description,
      niveau: role.niveau,
      niveau_label: role.niveauLabel,
    });
    setEditingCode(role.code);
    setRoleDialogOpen(true);
  };

  const saveRole = async () => {
    if (editingCode ? !canUpdateRole : !canCreateRole) {
      toast({ variant: "destructive", title: "Accès refusé", description: "Vous ne disposez pas de la permission requise pour cette opération." });
      return;
    }
    const currentRole = editingCode ? (roles.find((role) => role.code === editingCode) as (RoleDefinition & { actif?: boolean }) | undefined) : null;
    const code = editingCode || (roleDraft.code || "").trim().toLowerCase().replace(/[^a-z0-9_]/g, "_");
    const nom = String(roleDraft.nom || currentRole?.nom || "").trim();
    if (!code || !nom) {
      toast({ variant: "destructive", title: "Champs requis", description: editingCode ? "Le nom du rôle existant est introuvable." : "Code et nom du rôle obligatoires." });
      return;
    }
    setSaving(true);
    try {
      const payload = {
        code,
        nom,
        court: String(roleDraft.court || currentRole?.court || nom.slice(0, 6)).trim(),
        description: String(roleDraft.description ?? currentRole?.description ?? ""),
        niveau: Number(roleDraft.niveau ?? currentRole?.niveau) || 5,
        niveau_label: roleDraft.niveau_label || currentRole?.niveauLabel || "Opérationnel",
        actif: currentRole?.actif === false ? false : true,
      };
      const { error } = editingCode
        ? await (supabase as any).from("app_roles").update(payload).eq("code", editingCode)
        : await (supabase as any).from("app_roles").insert(payload);
      if (error) throw error;

      await logAdminAction({
        action: editingCode ? "MODIFICATION_ROLE" : "CREATION_ROLE",
        entite: "app_roles",
        entite_id: code,
        cible_libelle: payload.nom,
        nouvelle_valeur: payload,
      });

      toast({ title: "Succès", description: editingCode ? "Rôle modifié" : "Rôle créé" });
      setRoleDialogOpen(false);
      reloadRoles();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    } finally {
      setSaving(false);
    }
  };

  const confirmDeleteRole = async () => {
    if (!roleToDelete || !canUpdateRole) return;
    setSaving(true);
    try {
      // Désactivation (jamais de suppression définitive)
      const { error } = await (supabase as any).from("app_roles").update({ actif: false }).eq("code", roleToDelete.code);
      if (error) throw error;
      await logAdminAction({
        action: "DESACTIVATION_ROLE",
        entite: "app_roles",
        entite_id: roleToDelete.code,
        cible_libelle: roleToDelete.nom,
      });
      toast({ title: "Succès", description: "Rôle désactivé" });
      setRoleToDelete(null);
      reloadRoles();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    } finally {
      setSaving(false);
    }
  };

  // ---------- Matrice de permissions ----------
  const openPermissions = (role: RoleDefinition) => {
    setPermDialogRole(role);
    setPermDraft(matrix[role.code] || []);
  };

  const togglePerm = (code: string) => {
    setPermDraft((prev) => (prev.includes(code) ? prev.filter((c) => c !== code) : [...prev, code]));
  };

  const toggleModule = (codes: string[], checked: boolean) => {
    setPermDraft((prev) => (checked ? Array.from(new Set([...prev, ...codes])) : prev.filter((c) => !codes.includes(c))));
  };

  const savePermissionDefinition = async () => {
    const code = permissionDraft.code.trim().toLowerCase();
    const validCode = code.split(".").length === 2 && code.split(".").every((part) => /^[a-z][a-z0-9_]*$/.test(part));
    if (!validCode || !permissionDraft.module.trim() || !permissionDraft.action.trim() || !permissionDraft.libelle.trim()) {
      toast({ variant: "destructive", title: "Informations invalides", description: "Renseignez un code module.action, le module, l’action et le libellé." });
      return;
    }
    setSaving(true);
    try {
      const { error } = await (supabase as any).from("app_permissions").insert({ code, module: permissionDraft.module.trim(), action: permissionDraft.action.trim().toLowerCase().replace(/[^a-z0-9_]/g, "_"), libelle: permissionDraft.libelle.trim(), description: permissionDraft.description.trim(), actif: true });
      if (error) throw error;
      await logAdminAction({ action: "CREATION_PERMISSION", entite: "app_permissions", entite_id: code, cible_libelle: permissionDraft.libelle.trim(), nouvelle_valeur: permissionDraft });
      const { data, error: reloadError } = await (supabase as any).from("app_permissions").select("*").eq("actif", true).order("module").order("code");
      if (reloadError) throw reloadError;
      setCustomPermissions(data || []);
      setPermissionDraft({ code: "", module: "", action: "", libelle: "", description: "" });
      setPermissionDialogOpen(false);
      toast({ title: "Permission créée", description: "Disponible dans la matrice d’attribution des rôles. Les écrans concernés doivent utiliser ce code pour protéger une action." });
    } catch (error: any) { toast({ variant: "destructive", title: "Création impossible", description: getSafeErrorMessage(error) }); }
    finally { setSaving(false); }
  };

  const savePermissions = async () => {
    if (!permDialogRole) return;
    setSaving(true);
    try {
      const ancien = matrix[permDialogRole.code] || [];
      const { data: saved, error: saveError } = await (supabase as any).rpc("crm_set_role_permissions", {
        p_role_code: permDialogRole.code,
        p_permission_codes: permDraft,
      });
      if (saveError) throw saveError;
      if (saved?.success !== true) throw new Error("La matrice des permissions n'a pas été confirmée.");

      await logAdminAction({
        action: "MODIFICATION_PERMISSIONS_ROLE",
        entite: "role_permissions",
        entite_id: permDialogRole.code,
        cible_libelle: permDialogRole.nom,
        ancienne_valeur: { permissions: ancien },
        nouvelle_valeur: { permissions: permDraft },
      });

      toast({
        title: "Permissions enregistrées",
        description: `${permDraft.length} permission(s) appliquée(s) à ${permDialogRole.nom}.`,
      });
      setPermDialogRole(null);
      await reloadMatrix();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="space-y-6">
      {(!rolesFromDb || !matrixFromDb) && !loading && (
        <Card className="border-dashed">
          <CardContent className="flex items-start gap-3 py-4 text-sm text-muted-foreground">
            <Database className="h-4 w-4 mt-0.5 shrink-0" />
            <span>
              Le référentiel des rôles et des permissions n'est pas disponible en base. La gestion est désactivée
              jusqu'au rétablissement de <code>app_roles</code> et <code>role_permissions</code>.
            </span>
          </CardContent>
        </Card>
      )}

      {/* Attribution des rôles */}
      {canViewUsers && <Card>
        <CardHeader>
          <div className="flex items-center justify-between">
            <div>
              <CardTitle className="flex items-center gap-2">
                <Users className="h-5 w-5" />
                Attribution des Rôles aux Utilisateurs
              </CardTitle>
            </div>
            <Dialog open={assignDialogOpen} onOpenChange={setAssignDialogOpen}>
              <DialogTrigger asChild>
                <Button>
                  <Plus className="h-4 w-4 mr-2" />
                  Assigner un rôle
                </Button>
              </DialogTrigger>
              <DialogContent>
                <DialogHeader>
                  <DialogTitle>Assigner un rôle</DialogTitle>
                </DialogHeader>
                <div className="space-y-4 py-4">
                  <div className="space-y-2">
                    <Label>Utilisateur</Label>
                    <Select value={selectedProfile} onValueChange={(value) => {
                      const profile = profiles.find((p) => p.id === value);
                      const hasPrimary = Boolean(profile?.user_id && userRoles.some((ur) => ur.user_id === profile.user_id && ur.is_primary === true));
                      setSelectedProfile(value);
                      setSelectedRole("");
                      setSelectedPrimaryRole(!hasPrimary);
                    }}>
                      <SelectTrigger>
                        <SelectValue placeholder="Sélectionner un utilisateur" />
                      </SelectTrigger>
                      <SelectContent>
                        {profiles.filter((profile) => Boolean(profile.user_id) || (canCreateUsers && Boolean(profile.email))).map((profile) => (
                          <SelectItem key={profile.id} value={profile.id}>
                            <div className="flex min-w-0 flex-col items-start gap-0.5 py-0.5">
                              <span className="max-w-full truncate text-sm">{profile.nom_complet || profile.email}</span>
                              <span className="flex max-w-full flex-wrap gap-1">
                                {getUserRoles(profile.id).length
                                  ? getUserRoles(profile.id).map((userRole: any) => {
                                      const assignedRole = roles.find((role) => role.code === userRole.role);
                                      return <span key={userRole.id || userRole.role} className="max-w-full truncate rounded-sm bg-muted px-1.5 py-0.5 text-[9px] leading-tight text-muted-foreground">{assignedRole?.nom || roleLabel(userRole.role)}{userRole.is_primary ? " · principal" : ""}</span>;
                                    })
                                  : <span className="text-[9px] leading-tight text-muted-foreground">Aucun rôle assigné</span>}
                              </span>
                            </div>
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </div>
                  <div className="space-y-2">
                    <Label>Rôle à attribuer</Label>
                    <Select value={selectedRole} onValueChange={(value) => {
                      setSelectedRole(value);
                      setSelectedPrimaryRole(selectedProfileHasPrimary ? selectedProfilePrimaryRole?.role === value : true);
                    }}>
                      <SelectTrigger>
                        <SelectValue placeholder="Sélectionner un rôle" />
                      </SelectTrigger>
                      <SelectContent>
                        {roles.map((role) => (
                          <SelectItem key={role.code} value={role.code}>
                            {role.nom}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </div>
                  {selectedProfile && selectedRole && (
                    <label className="flex items-center gap-2 rounded-md border px-3 py-2 text-sm">
                      <Checkbox checked={selectedPrimaryRole} onCheckedChange={(checked)=>setSelectedPrimaryRole(checked===true)} />
                      <span>{selectedRoleIsCurrentPrimary ? "Rôle principal actuel" : "Définir comme rôle principal"}</span>
                    </label>
                  )}
                  <p className="text-xs text-muted-foreground">Le statut principal est enregistré dans la base de données et utilisé pour déterminer le périmètre principal de l’utilisateur.</p>
                </div>
                <DialogFooter>
                  <Button variant="outline" onClick={() => setAssignDialogOpen(false)}>
                    Annuler
                  </Button>
                  <Button onClick={handleAssignRole} disabled={saving}>
                    {saving && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}
                    Assigner
                  </Button>
                </DialogFooter>
              </DialogContent>
            </Dialog>
          </div>
        </CardHeader>
        <CardContent>
          <div className="rounded-lg border overflow-x-auto">
            <div className="mb-3"><TableSearchInput value={tableSearch} onChange={setTableSearch} placeholder="Rechercher un utilisateur ou un rôle…" /></div>
            <Table searchable={false}>
              <TableHeader>
                <TableRow>
                  <TableHead>Utilisateur</TableHead>
                  <TableHead>Département</TableHead>
                  <TableHead>Rôles assignés</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {loading ? (
                  <TableRow>
                    <TableCell colSpan={4} className="text-center py-8">
                      <Loader2 className="h-6 w-6 animate-spin mx-auto" />
                    </TableCell>
                  </TableRow>
                ) : profiles.length === 0 ? (
                  <TableRow>
                    <TableCell colSpan={4} className="text-center py-8 text-muted-foreground">
                      Aucun utilisateur
                    </TableCell>
                  </TableRow>
                ) : (
                  filteredProfiles.map((profile) => {
                    const profileRoles = getUserRoles(profile.id);
                    return (
                      <TableRow key={profile.id}>
                        <TableCell className="font-medium">
                          {profile.nom_complet || "Non renseigné"}
                          
                        </TableCell>
                        <TableCell className="text-sm text-muted-foreground">
                          {profile.departement || "—"}
                        </TableCell>
                        <TableCell>
                          <div className="flex flex-wrap gap-1">
                            {profileRoles.length === 0 ? (
                              <span className="text-muted-foreground text-sm">Aucun rôle</span>
                            ) : (
                              profileRoles.map((ur) => (
                                <Badge
                                  key={ur.id}
                                  variant={ur.role === APP_ROLES.PDG ? "destructive" : "secondary"}
                                  className="cursor-pointer hover:opacity-80"
                                  onClick={() => setUserRoleToRemove(ur)}
                                  title="Cliquer pour retirer"
                                >
                                  {roles.find((r) => r.code === ur.role)?.nom || ur.role}{ur.is_primary ? " · Principal" : ""} ×
                                </Badge>
                              ))
                            )}
                          </div>
                        </TableCell>
                        <TableCell className="text-right">
                          {(Boolean(profile.user_id) || canCreateUsers) && <Button
                            variant="ghost"
                            size="sm"
                            onClick={() => {
                              setSelectedProfile(profile.id);
                              setAssignDialogOpen(true);
                            }}
                          >
                            <Plus className="h-4 w-4" />
                          </Button>}
                        </TableCell>
                      </TableRow>
                    );
                  })
                )}
              </TableBody>
            </Table>
          </div>
        </CardContent>
      </Card>}

      {/* Définition des rôles + matrice */}
      <Card>
        <CardHeader>
          <div className="flex items-center justify-between">
            <div>
              <CardTitle className="flex items-center gap-2">
                <Shield className="h-5 w-5" />
                Définition des Rôles et Permissions
              </CardTitle>
            </div>
            {canManageRoles && (
              <div className="flex flex-wrap gap-2">
                <Button variant="outline" onClick={() => setPermissionDialogOpen(true)}><Plus className="h-4 w-4 mr-2" />Nouvelle permission</Button>
                {canCreateRole && <Button onClick={openCreateRole}><Plus className="h-4 w-4 mr-2" />Nouveau rôle</Button>}
              </div>
            )}
          </div>
        </CardHeader>
        <CardContent>
          <div className="rounded-lg border overflow-x-auto">
            <Table searchable={false}>
              <TableHeader>
                <TableRow>
                  <TableHead>Rôle</TableHead>
                  <TableHead>Niveau</TableHead>
                  <TableHead>Description</TableHead>
                  <TableHead className="text-center">Permissions</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {filteredRoles.map((role) => (
                  <TableRow key={role.code}>
                    <TableCell>
                      <Badge className={role.couleur}>{role.nom}</Badge>
                      
                    </TableCell>
                    <TableCell>
                      <Badge variant="outline" className="text-xs">
                        {role.niveauLabel} ({role.niveau})
                      </Badge>
                    </TableCell>
                    <TableCell>
                      <span className="text-sm text-muted-foreground">{role.description}</span>
                    </TableCell>
                    <TableCell className="text-center">
                      {canManageRoles && <Button variant="ghost" size="icon" className="h-7 w-7" title={`Gérer les permissions (${(matrix[role.code] || []).length})`} aria-label={`Gérer les permissions de ${role.nom}`} onClick={() => openPermissions(role)}>
                        <ShieldCheck className="h-4 w-4" />
                      </Button>}
                    </TableCell>
                    <TableCell className="text-right space-x-1">
                      {canUpdateRole && <Button variant="ghost" size="sm" onClick={() => openEditRole(role)}>
                            <Pencil className="h-4 w-4" />
                          </Button>}
                          {canUpdateRole && role.code !== APP_ROLES.PDG && (
                            <Button variant="ghost" size="sm" onClick={() => setRoleToDelete(role)}>
                              <Trash2 className="h-4 w-4 text-destructive" />
                            </Button>
                          )}
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2"><Shield className="h-5 w-5" />Postes non pourvus et postes prévisionnels</CardTitle>
          <CardDescription>Ces postes figurent dans le référentiel avec leur matrice de permissions. Ils ne sont pas attribués actuellement. Avant toute affectation, vérifiez la fiche de poste, le périmètre d’intervention et les droits associés.</CardDescription>
        </CardHeader>
        <CardContent>
          <div className="overflow-x-auto rounded-lg border">
            <Table searchable={false}>
              <TableHeader><TableRow><TableHead>Poste à prévoir</TableHead><TableHead>Niveau</TableHead><TableHead>Description</TableHead><TableHead className="text-center">Permissions préparées</TableHead><TableHead>Statut</TableHead></TableRow></TableHeader>
              <TableBody>
                {futureRoles.map((role) => <TableRow key={role.code}>
                  <TableCell className="font-medium">{role.nom}<p className="text-xs text-muted-foreground">{role.code}</p></TableCell>
                  <TableCell><Badge variant="outline">{role.niveauLabel} ({role.niveau})</Badge></TableCell>
                  <TableCell><span className="text-sm text-muted-foreground">{role.description}</span></TableCell>
                  <TableCell className="text-center">{canManageRoles && <Button variant="ghost" size="icon" className="h-7 w-7" title={`Configurer les permissions (${(matrix[role.code] || []).length})`} aria-label={`Configurer les permissions de ${role.nom}`} onClick={() => openPermissions(role)}><ShieldCheck className="h-4 w-4" /></Button>}<span className="ml-1 text-xs text-muted-foreground">{(matrix[role.code] || []).length}</span></TableCell>
                  <TableCell><Badge variant="secondary">{role.actif ? "Disponible · non attribué" : "Inactif"}</Badge></TableCell>
                </TableRow>)}
              </TableBody>
            </Table>
          </div>
          {futureRoles.length===0&&<p className="p-4 text-sm text-muted-foreground">Aucun poste futur n’est enregistré.</p>}
        </CardContent>
      </Card>

      {/* Contrôle de cohérence */}
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <Database className="h-5 w-5" />
            Contrôle de cohérence
          </CardTitle>
          <CardDescription>Divergences entre rôles attribués, référentiel officiel et départements</CardDescription>
        </CardHeader>
        <CardContent className="space-y-3 text-sm">
          <div className="flex flex-wrap gap-2">
            <Badge variant="outline">{roles.length} rôles officiels</Badge>
            <Badge variant="outline">{new Set(Object.values(matrix).flat()).size} permissions</Badge>
            <Badge variant="outline">{departements.length} départements</Badge>
            <Badge variant={divergences.length ? "destructive" : "secondary"}>
              {divergences.length} rôle(s) obsolète(s)
            </Badge>
            <Badge variant={sansRole.length ? "destructive" : "secondary"}>
              {sansRole.length} utilisateur(s) sans rôle
            </Badge>
          </div>
          {divergences.length > 0 && (
            <ul className="list-disc pl-5 text-muted-foreground">
              {divergences.map((d) => (
                <li key={d.id}>
                  {d.nom} : « {d.role} » → rôle absent du catalogue actif
                </li>
              ))}
            </ul>
          )}
          {sansRole.length > 0 && (
            <p className="text-muted-foreground">
              Sans rôle : {sansRole.map((p) => p.nom_complet || p.email).join(", ")}
            </p>
          )}
        </CardContent>
      </Card>


      <Dialog open={permissionDialogOpen} onOpenChange={setPermissionDialogOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Créer une permission</DialogTitle>
            <DialogDescription>Ajoutez un code à la matrice, puis utilisez-le pour protéger l’action concernée.</DialogDescription>
          </DialogHeader>
          <div className="space-y-3">
            <div className="space-y-1"><Label>Code unique (module.action) *</Label><Input value={permissionDraft.code} onChange={(e) => setPermissionDraft({ ...permissionDraft, code: e.target.value })} placeholder="ex. plantations.exporter" /></div>
            <div className="grid gap-3 sm:grid-cols-2">
              <div className="space-y-1"><Label>Module *</Label><Input value={permissionDraft.module} onChange={(e) => setPermissionDraft({ ...permissionDraft, module: e.target.value })} placeholder="Plantations" /></div>
              <div className="space-y-1"><Label>Action *</Label><Input value={permissionDraft.action} onChange={(e) => setPermissionDraft({ ...permissionDraft, action: e.target.value })} placeholder="exporter" /></div>
            </div>
            <div className="space-y-1"><Label>Libellé *</Label><Input value={permissionDraft.libelle} onChange={(e) => setPermissionDraft({ ...permissionDraft, libelle: e.target.value })} placeholder="Exporter les plantations" /></div>
            <div className="space-y-1"><Label>Description</Label><Textarea value={permissionDraft.description} onChange={(e) => setPermissionDraft({ ...permissionDraft, description: e.target.value })} placeholder="Décrivez précisément l’action autorisée." /></div>
          </div>
          <DialogFooter><Button variant="outline" onClick={() => setPermissionDialogOpen(false)}>Annuler</Button><Button onClick={savePermissionDefinition} disabled={saving}>{saving && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}Créer la permission</Button></DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Dialog CRUD rôle */}
      <Dialog open={roleDialogOpen} onOpenChange={setRoleDialogOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{editingCode ? "Modifier le rôle" : "Nouveau rôle"}</DialogTitle>
            
          </DialogHeader>
          <div className="space-y-4 py-2">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div className="space-y-2">
                <Label>Code *</Label>
                <Input
                  value={roleDraft.code}
                  disabled={!!editingCode}
                  onChange={(e) => setRoleDraft({ ...roleDraft, code: e.target.value })}
                  placeholder="ex. : chef_equipe_commercial"
                />
              </div>
              <div className="space-y-2">
                <Label>Abréviation</Label>
                <Input
                  value={roleDraft.court}
                  onChange={(e) => setRoleDraft({ ...roleDraft, court: e.target.value })}
                  placeholder="ex. : CEC"
                />
              </div>
            </div>
            <div className="space-y-2">
              <Label>Nom *</Label>
              <Input value={roleDraft.nom} onChange={(e) => setRoleDraft({ ...roleDraft, nom: e.target.value })} />
            </div>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div className="space-y-2">
                <Label>Niveau</Label>
                <Input
                  type="number"
                  min={1}
                  max={9}
                  value={roleDraft.niveau}
                  onChange={(e) => setRoleDraft({ ...roleDraft, niveau: e.target.value })}
                />
              </div>
              <div className="space-y-2">
                <Label>Libellé du niveau</Label>
                <Select
                  value={roleDraft.niveau_label}
                  onValueChange={(v) => setRoleDraft({ ...roleDraft, niveau_label: v })}
                >
                  <SelectTrigger>
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="Direction Suprême">Direction Suprême</SelectItem>
                    <SelectItem value="Direction">Direction</SelectItem>
                    <SelectItem value="Management">Management</SelectItem>
                    <SelectItem value="Encadrement">Encadrement</SelectItem>
                    <SelectItem value="Opérationnel">Opérationnel</SelectItem>
                  </SelectContent>
                </Select>
              </div>
            </div>
            <div className="space-y-2">
              <Label>Description</Label>
              <Textarea
                value={roleDraft.description}
                onChange={(e) => setRoleDraft({ ...roleDraft, description: e.target.value })}
              />
            </div>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setRoleDialogOpen(false)}>
              Annuler
            </Button>
            <Button onClick={saveRole} disabled={saving}>
              {saving && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}
              Enregistrer
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Dialog matrice de permissions */}
      <Dialog open={!!permDialogRole} onOpenChange={(o) => !o && setPermDialogRole(null)}>
        <DialogContent className="max-w-3xl max-h-[85vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Permissions — {permDialogRole?.nom}</DialogTitle>
            <DialogDescription>
              Les permissions cochées sont immédiatement appliquées dans toute l'application après enregistrement.
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-5">
            {Object.entries(permissionGroups).map(([module, perms]) => {
              const codes = perms.map((p) => p.code);
              const allChecked = codes.every((c) => permDraft.includes(c));
              return (
                <div key={module} className="space-y-2 border rounded-lg p-3">
                  <div className="flex items-center justify-between">
                    <h4 className="font-medium text-sm">{module}</h4>
                    <label className="flex items-center gap-2 text-xs text-muted-foreground cursor-pointer">
                      <Checkbox
                        checked={allChecked}
                                                onCheckedChange={(c) => toggleModule(codes, !!c)}
                      />
                      Tout le module
                    </label>
                  </div>
                  <div className="grid grid-cols-1 md:grid-cols-2 gap-2 pl-1">
                    {perms.map((permission) => (
                      <div key={permission.code} className="flex items-center space-x-2">
                        <Checkbox
                          id={`${permDialogRole?.code}-${permission.code}`}
                          checked={permDraft.includes(permission.code)}
                                                    onCheckedChange={() => togglePerm(permission.code)}
                        />
                        <label htmlFor={`${permDialogRole?.code}-${permission.code}`} className="text-sm cursor-pointer">
                          {permission.libelle}
                          <span className="block text-[11px] text-muted-foreground">{permission.code}</span>
                        </label>
                      </div>
                    ))}
                  </div>
                </div>
              );
            })}
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setPermDialogRole(null)}>
              Fermer
            </Button>
            <Button
              onClick={savePermissions}
              disabled={saving || !canManageRoles}
            >
              {saving && <Loader2 className="h-4 w-4 mr-2 animate-spin" />}
              Enregistrer les permissions
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <ConfirmDialog
        open={!!roleToDelete}
        onOpenChange={(o) => !o && setRoleToDelete(null)}
        title="Désactiver ce rôle ?"
        description={`Le rôle « ${roleToDelete?.nom} » sera désactivé (aucune suppression définitive). Les utilisateurs concernés perdront les accès associés.`}
        confirmLabel="Désactiver"
        destructive
        loading={saving}
        onConfirm={confirmDeleteRole}
      />

      <ConfirmDialog
        open={!!userRoleToRemove}
        onOpenChange={(o) => !o && setUserRoleToRemove(null)}
        title="Retirer ce rôle ?"
        description={`Le rôle « ${roleLabel(userRoleToRemove?.role)} » sera retiré à cet utilisateur.`}
        confirmLabel="Retirer"
        destructive
        loading={saving}
        onConfirm={confirmRemoveRole}
      />
    </div>
  );
};

export default GestionRoles;
