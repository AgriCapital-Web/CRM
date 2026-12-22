import { useState, useEffect, useMemo } from "react";
import { useForm } from "react-hook-form";
import { zodResolver } from "@hookform/resolvers/zod";
import { userFormSchema } from "@/lib/userFormSchema";
import { supabase } from "@/integrations/supabase/client";
import { uploadFile } from "@/utils/storage";
import { useToast } from "@/hooks/use-toast";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Checkbox } from "@/components/ui/checkbox";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { getSafeErrorMessage } from "@/lib/safeError";
import { useAppRoles, useDepartementsEntreprise } from "@/hooks/useReferentiels";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import FileUploadVisual from "@/components/ui/file-upload-visual";
import { logAdminAction } from "@/lib/audit";
import { useSystemReferences } from "@/hooks/useSystemReferences";
import RoleGeographyFields from "@/components/common/RoleGeographyFields";
import { usePermissions } from "@/hooks/usePermissions";


interface UtilisateurFormProps {
  utilisateur?: any;
  onSuccess: () => void;
  onCancel: () => void;
}

const UtilisateurFormNew = ({ utilisateur, onSuccess, onCancel }: UtilisateurFormProps) => {
  const { register, handleSubmit, setValue, watch, formState: { errors } } = useForm({
    resolver: zodResolver(userFormSchema),
    defaultValues: utilisateur ? {
      ...utilisateur,
      nom: utilisateur.nom || String(utilisateur.nom_complet || "").trim().split(/\s+/).slice(-1)[0] || "",
      prenoms: utilisateur.prenoms || String(utilisateur.nom_complet || "").trim().split(/\s+/).slice(0,-1).join(" ") || "",
      telephone_principal_whatsapp: Boolean(utilisateur.telephone_principal_whatsapp ?? utilisateur.telephone_whatsapp),
      telephone_whatsapp: Boolean(utilisateur.telephone_principal_whatsapp ?? utilisateur.telephone_whatsapp),
      telephone_secondaire_whatsapp: Boolean(utilisateur.telephone_secondaire_whatsapp),
    } : {
      telephone_principal_whatsapp: false,
      telephone_whatsapp: false,
      telephone_secondaire_whatsapp: false,
    },
  });
  const { toast } = useToast();
  const { can, capabilities } = usePermissions();
  const canManageRoles = can("roles.manage_permissions") || can("utilisateurs.manage_roles") || capabilities.globalAdmin;
  const canCreateUsers = can("utilisateurs.create") || capabilities.globalAdmin;
  const canManagePayroll = can("finance.payroll") || can("finance.manage");
  const canManageCommission = can("finance.manage");
  const canAssignRoles = canManageRoles || (!utilisateur && canCreateUsers);
  const [loading, setLoading] = useState(false);
  const [createdAccount, setCreatedAccount] = useState<{ user_id: string; tempPassword: string } | null>(null);
  const [selectedRole, setSelectedRole] = useState<string>(utilisateur?.user_roles?.find((item: any) => item.is_primary)?.role || utilisateur?.user_roles?.[0]?.role || "");
  const [equipes, setEquipes] = useState<any[]>([]);
  const [showEquipe, setShowEquipe] = useState(false);
  const [teamOptionsLoaded, setTeamOptionsLoaded] = useState(false);
  const [teamOptionsError, setTeamOptionsError] = useState("");
  const [roleCoverage, setRoleCoverage] = useState<string | null>(null);
  const [roleCoverageLoading, setRoleCoverageLoading] = useState(false);
  const [photoPreview, setPhotoPreview] = useState<string>(utilisateur?.photo_url || "");
  const [photoFile, setPhotoFile] = useState<File | null>(null);
  const [pieceRectoFile, setPieceRectoFile] = useState<File | null>(null);
  const [pieceVersoFile, setPieceVersoFile] = useState<File | null>(null);
  const [piecePassportFile, setPiecePassportFile] = useState<File | null>(null);
  const relationRH = watch("relation_rh");
  const primaryIsWhatsapp = Boolean(watch("telephone_principal_whatsapp") ?? watch("telephone_whatsapp"));
  const secondaryIsWhatsapp = Boolean(watch("telephone_secondaire_whatsapp"));
  const departementSelectionne = watch("departement") ?? utilisateur?.departement;

  // Référentiels dynamiques : la base de données est la seule source de vérité.
  const { departements: departementsEntreprise, requiresCoverage } = useDepartementsEntreprise();
  const { roles: rolesDisponibles } = useAppRoles();
  const { byCategory: refs } = useSystemReferences(["piece_identite","relation_rh"]);

  useEffect(() => {
    if (!rolesDisponibles.length || !selectedRole) return;
    if (!rolesDisponibles.some((role) => role.code === selectedRole)) setSelectedRole("");
  }, [rolesDisponibles, selectedRole]);

  // Les règles de couverture et les équipes compatibles viennent des référentiels SQL.
  const effectiveRole = selectedRole;
  const needsCoverage = useMemo(
    () => Boolean(roleCoverage && roleCoverage !== "global"),
    [roleCoverage],
  );
  const requiredGeoLevel = (): "district_id" | "region_id" | "departement_geo_id" | "sous_prefecture_id" | null => {
    switch (roleCoverage) {
      case "district": return "district_id";
      case "region": return "region_id";
      case "departement": return "departement_geo_id";
      case "sous_prefecture": return "sous_prefecture_id";
      default: return null;
    }
  };

  useEffect(() => {
    let active = true;
    setRoleCoverage(null);
    if (!effectiveRole) {
      setRoleCoverageLoading(false);
      return () => { active = false; };
    }
    setRoleCoverageLoading(true);
    void (async () => {
      const { data, error } = await (supabase as any)
        .from("app_roles")
        .select("niveau_couverture")
        .eq("code", effectiveRole)
        .eq("actif", true)
        .maybeSingle();
      if (!active) return;
      setRoleCoverage(error ? null : (data?.niveau_couverture || "global"));
      setRoleCoverageLoading(false);
    })();
    return () => { active = false; };
  }, [effectiveRole]);

  useEffect(() => {
    void fetchEquipes(departementSelectionne);
  }, [departementSelectionne]);

  const fetchEquipes = async (department?: string) => {
    setTeamOptionsLoaded(false);
    setTeamOptionsError("");
    const { data, error } = await (supabase as any).rpc("get_team_options_for_department", {
      p_departement: department || "",
    });
    if (error) {
      setEquipes([]);
      setShowEquipe(["commercial", "technique"].includes(String(department || "").trim().toLowerCase()));
      setTeamOptionsError(getSafeErrorMessage(error));
      setTeamOptionsLoaded(true);
      return;
    }
    setEquipes(data?.equipes || []);
    setShowEquipe(data?.requires_team === true);
    setTeamOptionsLoaded(true);
  };

  const savePrimaryZoneAssignment = async (userId: string, data: any) => {
    const field = needsCoverage ? requiredGeoLevel() : null;
    const zoneId = field ? (data[field] || utilisateur?.[field] || null) : null;
    const zoneType = field === "district_id" ? "district" : field === "region_id" ? "region" : field === "departement_geo_id" ? "departement" : field === "sous_prefecture_id" ? "sous_prefecture" : null;
    const { error } = await (supabase as any).rpc("set_user_primary_zone_assignment", {
      p_user_id: userId,
      p_zone_type: zoneId ? zoneType : null,
      p_zone_id: zoneId,
    });
    if (error) throw error;
  };

  useEffect(() => {
    if (!utilisateur?.user_id || !needsCoverage || roleCoverageLoading) return;
    const field = requiredGeoLevel();
    const zoneType = field === "district_id" ? "district" : field === "region_id" ? "region" : field === "departement_geo_id" ? "departement" : field === "sous_prefecture_id" ? "sous_prefecture" : null;
    if (!field || !zoneType) return;
    void (async () => {
      const { data, error } = await (supabase as any).from("zone_assignments").select("zone_id").eq("user_id", utilisateur.user_id).eq("zone_type", zoneType).limit(1).maybeSingle();
      if (!error && data?.zone_id) setValue(field, data.zone_id);
    })();
  }, [utilisateur?.user_id, selectedRole, needsCoverage, roleCoverage, roleCoverageLoading, setValue]);



  const onSubmit = async (data: any) => {
    if (canAssignRoles && !selectedRole) {
      toast({ variant: "destructive", title: "Rôle requis", description: "Sélectionnez un rôle officiel." });
      return;
    }
    if (canAssignRoles && effectiveRole && roleCoverageLoading) {
      toast({ variant: "destructive", title: "Référentiel en chargement", description: "La couverture du rôle attribué est en cours de vérification. Réessayez dans un instant." });
      return;
    }
    if (canAssignRoles && effectiveRole && roleCoverage === null) {
      toast({ variant: "destructive", title: "Couverture indisponible", description: "Impossible de vérifier le niveau de couverture du rôle dans le référentiel." });
      return;
    }
    if (!teamOptionsLoaded) {
      toast({ variant: "destructive", title: "Équipes en chargement", description: "Attendez la fin du chargement des équipes avant d'enregistrer la fiche." });
      return;
    }
    if (teamOptionsError) {
      toast({ variant: "destructive", title: "Référentiel des équipes indisponible", description: "Aucune donnée d'équipe ne sera effacée. Réessayez lorsque le référentiel sera disponible." });
      return;
    }
    if (showEquipe && data.equipe_id && !equipes.some((item) => item.id === data.equipe_id)) {
      toast({ variant: "destructive", title: "Équipe invalide", description: "L'équipe sélectionnée n'appartient pas au département actuel." });
      return;
    }
    if (showEquipe && !data.equipe_id) {
      toast({ variant: "destructive", title: "Équipe requise", description: "Sélectionnez une équipe active compatible avec le département." });
      return;
    }
    const requiredGeo = canAssignRoles && needsCoverage ? requiredGeoLevel() : null;
    const existingGeoValue = requiredGeo ? (utilisateur?.[requiredGeo] || (requiredGeo === "departement_geo_id" ? utilisateur?.departement_geo_id : null)) : null;
    if (requiredGeo && !data[requiredGeo] && !existingGeoValue) {
      toast({ variant: "destructive", title: "Couverture requise", description: "Sélectionnez la zone géographique exigée par le rôle attribué." });
      return;
    }
    const normalizedNom = String(data.nom || "").trim().toLocaleUpperCase("fr-FR");
    const normalizedPrenoms = String(data.prenoms || "").trim().toLocaleUpperCase("fr-FR");
    const fullName = [normalizedPrenoms, normalizedNom].filter(Boolean).join(" ");
    setLoading(true);
    try {

      let photoUrl = utilisateur?.photo_url;
      let pieceRectoUrl = utilisateur?.piece_identite_recto_url || utilisateur?.piece_identite_url || null;
      let pieceVersoUrl = utilisateur?.piece_identite_verso_url || null;
      let piecePassportUrl = utilisateur?.piece_identite_page_principale_url || null;

      // Les photos administrées sont rangées dans le dossier du compte cible.
      const file = photoFile;
      if (file && utilisateur) {
        const targetUserId = utilisateur?.user_id || utilisateur?.id;
        if (!targetUserId) throw new Error("Compte utilisateur introuvable");
        const uploadedPhoto = await uploadFile("photos-profils", file, `profiles/${targetUserId}`);
        if (!uploadedPhoto?.path) throw new Error("Téléversement de la photo impossible.");
        // Stocke uniquement le chemin; l'URL signée courte est générée à l'affichage.
        photoUrl = uploadedPhoto.path;
      }

      if (utilisateur) {
        const targetUserId = utilisateur?.user_id || utilisateur?.id;
        if (!targetUserId) throw new Error("Compte utilisateur introuvable");
        const uploadIdentity = async (file: File | null, side: string) => {
          if (!file) return null;
          const uploaded = await uploadFile("pieces-identite", file, `profiles/${targetUserId}`);
          if (!uploaded?.path) throw new Error(`Téléversement de la pièce d'identité impossible : ${side}`);
          return uploaded.path;
        };
        if (data.type_piece_identite === "passeport") {
          piecePassportUrl = (await uploadIdentity(piecePassportFile, "passport")) || piecePassportUrl;
          pieceRectoUrl = null;
          pieceVersoUrl = null;
        } else {
          pieceRectoUrl = (await uploadIdentity(pieceRectoFile, "recto")) || pieceRectoUrl;
          pieceVersoUrl = (await uploadIdentity(pieceVersoFile, "verso")) || pieceVersoUrl;
          piecePassportUrl = null;
        }

        // Mise à jour sécurisée et atomique du profil, de l'identité, des rôles et de la couverture.
        const uid = utilisateur.user_id ? String(utilisateur.user_id) : null;
        const ancienRole = String(utilisateur?.user_roles?.find((item: any) => item.is_primary)?.role || utilisateur?.user_roles?.[0]?.role || "");
        const roleChanged = Boolean(uid && canManageRoles && selectedRole && selectedRole !== ancienRole);
        const zoneField = canAssignRoles && uid && needsCoverage ? requiredGeoLevel() : null;
        const zoneType = zoneField === "district_id" ? "district"
          : zoneField === "region_id" ? "region"
          : zoneField === "departement_geo_id" ? "departement"
          : zoneField === "sous_prefecture_id" ? "sous_prefecture"
          : null;
        const zoneId = zoneField ? (data[zoneField] || utilisateur?.[zoneField] || null) : null;
        if (canAssignRoles && uid && needsCoverage && !zoneId) {
          throw new Error("La couverture géographique exigée par le rôle est obligatoire.");
        }

        const profileData: Record<string, unknown> = {
          nom: normalizedNom,
          prenoms: normalizedPrenoms,
          genre: data.genre,
          nom_complet: fullName,
          username: String(data.username || "").trim().toLowerCase(),
          email: String(data.email || "").trim().toLowerCase(),
          telephone: data.telephone || null,
          telephone_indicatif: data.telephone_indicatif || null,
          telephone_local: data.telephone_local || null,
          telephone_principal_whatsapp: primaryIsWhatsapp,
          telephone_whatsapp: primaryIsWhatsapp,
          telephone_secondaire: data.telephone_secondaire || null,
          telephone_secondaire_local: data.telephone_secondaire_local || null,
          telephone_secondaire_indicatif: data.telephone_secondaire_indicatif || null,
          telephone_secondaire_whatsapp: secondaryIsWhatsapp,
          whatsapp: data.whatsapp || null,
          whatsapp_indicatif: data.whatsapp_indicatif || null,
          whatsapp_local: data.whatsapp_local || null,
          departement: data.departement || null,
          relation_rh: data.relation_rh || null,
          equipe_id: showEquipe ? (data.equipe_id || null) : null,
          photo_url: photoUrl || null,
          type_piece_identite: data.type_piece_identite || null,
          numero_piece_identite: data.numero_piece_identite || null,
          piece_identite_url: pieceRectoUrl || null,
          piece_identite_recto_url: pieceRectoUrl || null,
          piece_identite_verso_url: pieceVersoUrl || null,
          piece_identite_page_principale_url: piecePassportUrl || null,
          ...(!uid ? { district_id: data.district_id || null, region_id: data.region_id || null } : {}),
          ...(canManagePayroll ? {
            salaire_base: data.salaire_base === "" || data.salaire_base == null ? null : Number(data.salaire_base),
          } : {}),
          ...(canManageCommission ? {
            taux_commission: data.taux_commission === "" || data.taux_commission == null ? null : Number(data.taux_commission),
          } : {}),
        };

        const { data: updateResult, error: updateError } = await supabase.functions.invoke("admin-manage-user", {
          body: {
            action: "update_profile",
            profile_id: utilisateur.id,
            user_id: uid,
            profile_data: profileData,
            update_roles: roleChanged,
            primary_role: roleChanged ? selectedRole : null,
            sync_zone: Boolean(uid && canAssignRoles),
            zone_type: zoneType,
            zone_id: zoneId,
          },
        });
        if (updateError || updateResult?.error || updateResult?.success !== true || updateResult?.database_verified !== true) {
          throw new Error(updateResult?.error || updateError?.message || "La modification du profil n'a pas été confirmée en base.");
        }

        await logAdminAction({
          action: "MODIFICATION_UTILISATEUR",
          entite: "profiles",
          entite_id: utilisateur.id,
          cible_user_id: uid,
          cible_libelle: fullName,
          ancienne_valeur: { role: ancienRole, departement: utilisateur?.departement },
          nouvelle_valeur: { role: selectedRole, departement: data.departement, telephone_principal_whatsapp: primaryIsWhatsapp, telephone_secondaire_whatsapp: secondaryIsWhatsapp },
        });
        toast({
          title: "Succès",
          description: uid
            ? "Utilisateur, identité de connexion et champs associés enregistrés et vérifiés."
            : "Profil interne enregistré et vérifié. Aucun compte de connexion n'est associé à cette fiche.",
        });

      } else {
        let tempPassword = createdAccount?.tempPassword || "";
        let result: any;
        if (createdAccount) {
          // Reprendre les opérations secondaires sans recréer un compte déjà créé.
          result = { success: true, user_id: createdAccount.user_id };
        } else {
          const { data: createdResult, error } = await supabase.functions.invoke("admin-manage-user", {
            body: {
            action: "create_user",
            username: data.username,
            email: data.email,
            nom_complet: fullName,
            nom: normalizedNom,
            prenoms: normalizedPrenoms,
            genre: data.genre,
            telephone: data.telephone || null,
            telephone_indicatif: data.telephone_indicatif || null,
            telephone_local: data.telephone_local || null,
            telephone_principal_whatsapp: primaryIsWhatsapp,
            telephone_whatsapp: primaryIsWhatsapp,
            telephone_secondaire: data.telephone_secondaire || null,
            telephone_secondaire_local: data.telephone_secondaire_local || null,
            telephone_secondaire_indicatif: data.telephone_secondaire_indicatif || null,
            telephone_secondaire_whatsapp: secondaryIsWhatsapp,
            whatsapp: data.whatsapp || null,
            whatsapp_indicatif: data.whatsapp_indicatif || null,
            whatsapp_local: data.whatsapp_local || null,
            departement: data.departement || null,
            equipe_id: data.equipe_id || null,
            relation_rh: data.relation_rh || null,
            taux_commission: data.taux_commission || null,
            district_id: data.district_id || null,
            region_id: data.region_id || null,
            photo_url: photoUrl,
            type_piece_identite: data.type_piece_identite || null,
            numero_piece_identite: data.numero_piece_identite || null,
            role: selectedRole,
            }
          });

          if (error) throw error;
          if (!createdResult?.success || !createdResult?.user_id) throw new Error(createdResult?.error || "Le compte utilisateur n’a pas été confirmé.");
          result = createdResult;
          // Mémoriser le compte dès sa création : une erreur de salaire ou de média
          // ne doit pas obliger à recréer le même compte à la prochaine tentative.
          tempPassword = createdResult.temp_password || tempPassword;
          setCreatedAccount({ user_id: result.user_id, tempPassword });
        }

        const baseSalary = data.salaire_base === "" || data.salaire_base == null ? null : Number(data.salaire_base);
        const { data: newProfile, error: newProfileError } = await (supabase as any).from("profiles")
          .select("id").eq("user_id", result.user_id).single();
        if (newProfileError) throw newProfileError;
        if (canManagePayroll && baseSalary !== null && Number.isFinite(baseSalary) && baseSalary > 0) {
          const { error: salaryConfigError } = await (supabase as any).from("finance_salary_profiles")
            .upsert({ profile_id: newProfile.id, base_salary: baseSalary, pay_day: 28, active: true }, { onConflict: "profile_id" });
          if (salaryConfigError) throw salaryConfigError;
        }
        if (can("system.global_admin") && data.taux_commission !== "" && data.taux_commission != null) {
          const { error: commissionError } = await (supabase as any).from("profiles")
            .update({ taux_commission: Number(data.taux_commission) })
            .eq("id", newProfile.id);
          if (commissionError) throw commissionError;
        }

        if (file && result.user_id) {
          const uploadedPhoto = await uploadFile("photos-profils", file, `profiles/${result.user_id}`);
          if (!uploadedPhoto?.path) throw new Error("Téléversement de la photo impossible.");
          const { error: photoProfileError } = await (supabase as any)
            .from("profiles")
            .update({ photo_url: uploadedPhoto.path })
            .eq("user_id", result.user_id);
          if (photoProfileError) throw photoProfileError;
        }

        if (result.user_id && (pieceRectoFile || pieceVersoFile || piecePassportFile)) {
          const uploadIdentity = async (file: File | null, side: string) => {
            if (!file) return null;
            const uploaded = await uploadFile("pieces-identite", file, `profiles/${result.user_id}`);
            if (!uploaded?.path) throw new Error(`Téléversement de la pièce d'identité impossible : ${side}`);
            return uploaded.path;
          };
          let recto = null, verso = null, passport = null;
          if (data.type_piece_identite === "passeport") {
            passport = await uploadIdentity(piecePassportFile, "passport");
          } else {
            recto = await uploadIdentity(pieceRectoFile, "recto");
            verso = await uploadIdentity(pieceVersoFile, "verso");
          }
          const { error: identityError } = await (supabase as any).from("profiles").update({
            piece_identite_url: recto,
            piece_identite_recto_url: recto,
            piece_identite_verso_url: verso,
            piece_identite_page_principale_url: passport,
            type_piece_identite: data.type_piece_identite || null,
            numero_piece_identite: data.numero_piece_identite || null,
          }).eq("user_id", result.user_id);
          if (identityError) throw identityError;
        }

        await savePrimaryZoneAssignment(result.user_id, data);

        toast({
          title: createdAccount ? "Enregistrement du compte terminé" : "Utilisateur créé",
          description: `Mot de passe temporaire (à communiquer en privé): ${tempPassword}`,
          duration: 20000,
        });
        setCreatedAccount(null);
      }
      onSuccess();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    } finally {
      setLoading(false);
    }
  };



  return (
    <form onSubmit={handleSubmit(onSubmit, (invalid: any) => {
      const firstError = Object.values(invalid || {}).find(Boolean) as any;
      toast({
        variant: "destructive",
        title: "Informations à corriger",
        description: firstError?.message || "Vérifiez les champs obligatoires avant de valider.",
      });
    })} className={`user-form min-w-0 ${utilisateur ? "user-edit-compact" : "space-y-4 sm:space-y-6"}`}>
      <Card>
        <CardHeader>
          <CardTitle className="text-lg sm:text-xl leading-tight">Informations Personnelles</CardTitle>
        </CardHeader>
        <CardContent className="grid grid-cols-1 sm:grid-cols-2 gap-4 min-w-0">
          <div className="space-y-2">
            <Label>Nom *</Label>
            <Input {...register("nom", { required: true, onChange: e => setValue("nom", e.target.value.toLocaleUpperCase("fr-FR")) })} defaultValue={utilisateur?.nom || String(utilisateur?.nom_complet || "").trim().split(/\s+/).slice(-1)[0] || ""} />
            {errors.nom?.message && <p className="text-sm text-destructive">{String(errors.nom.message)}</p>}
          </div>
          <div className="space-y-2">
            <Label>Prénom *</Label>
            <Input {...register("prenoms", { required: true, onChange: e => setValue("prenoms", e.target.value.toLocaleUpperCase("fr-FR")) })} defaultValue={utilisateur?.prenoms || String(utilisateur?.nom_complet || "").trim().split(/\s+/).slice(0,-1).join(" ") || ""} />
            {errors.prenoms?.message && <p className="text-sm text-destructive">{String(errors.prenoms.message)}</p>}
          </div>

          <div className="space-y-2">
            <Label>Genre *</Label>
            <Select value={watch("genre") || ""} onValueChange={(value) => setValue("genre", value as "M" | "F", { shouldValidate: true })}>
              <SelectTrigger className="w-full min-w-0"><SelectValue placeholder="Sélectionner le genre" /></SelectTrigger>
              <SelectContent><SelectItem value="F">Féminin (F)</SelectItem><SelectItem value="M">Masculin (M)</SelectItem></SelectContent>
            </Select>
            {errors.genre?.message && <p className="text-sm text-destructive">{String(errors.genre.message)}</p>}
          </div>

          <div className="space-y-2">
            <Label>Identifiant *</Label>
            <Input {...register("username", { required: true })} />
            {errors.username?.message && <p className="text-sm text-destructive">{String(errors.username.message)}</p>}
          </div>

          {!utilisateur && <div className="sm:col-span-2 rounded-md border border-primary/20 bg-primary/5 p-3 text-sm"><span className="font-medium">Un mot de passe initial unique sera généré et affiché après la création.</span> Le changement sera obligatoire à la première connexion.</div>}

          <div className="space-y-2">
            <Label>Email *</Label>
            <Input type="email" {...register("email", { required: true })} />
            {errors.email?.message && <p className="text-sm text-destructive">{String(errors.email.message)}</p>}
          </div>

          <div className="space-y-2">
            <Label>Numéro principal</Label>
            <CountryPhoneInput label="" countryCode={watch("telephone_indicatif")||undefined} localValue={watch("telephone_local") || (() => { const raw=String(watch("telephone") || ""); const cc=String(watch("telephone_indicatif") || ""); return raw.startsWith(cc) ? raw.slice(cc.length) : raw; })()} onChange={v=>{setValue("telephone_indicatif",v.callingCode);setValue("telephone_local",v.localValue);setValue("telephone",v.internationalValue)}}/>
            {errors.telephone?.message && <p className="text-sm text-destructive">{String(errors.telephone.message)}</p>}
            <label className="flex items-center gap-2 text-xs"><Checkbox checked={primaryIsWhatsapp} onCheckedChange={v=>{const checked=v===true;setValue("telephone_principal_whatsapp",checked,{shouldDirty:true,shouldValidate:true});setValue("telephone_whatsapp",checked,{shouldDirty:true});}} />Dispose d'un compte WhatsApp !</label>
          </div>

          <div className="min-w-0 space-y-2">
            <Label>Numéro secondaire (facultatif)</Label>
            <div className="flex min-w-0 flex-col gap-2 lg:flex-row lg:items-end">
              <div className="min-w-0 flex-1"><CountryPhoneInput label="" countryCode={watch("telephone_secondaire_indicatif")||undefined} localValue={watch("telephone_secondaire_local") || String(watch("telephone_secondaire") || "").replace(/^\+?\d{1,4}/, "")} onChange={v=>{setValue("telephone_secondaire_indicatif",v.callingCode);setValue("telephone_secondaire_local",v.localValue);setValue("telephone_secondaire",v.internationalValue)}}/></div>
              {utilisateur && <div className="w-full shrink-0 lg:w-28"><FileUploadVisual label="Photo de profil" field="photo" accept="image/*" compact currentPreview={photoPreview} onFileChange={(_,f,p)=>{setPhotoPreview(p);setPhotoFile(f)}} /></div>}
            </div>
            <label className="flex items-center gap-2 text-xs"><Checkbox checked={secondaryIsWhatsapp} onCheckedChange={v=>setValue("telephone_secondaire_whatsapp",v===true,{shouldDirty:true,shouldValidate:true})} />Dispose d'un compte WhatsApp !</label>
          </div>
        </CardContent>
      </Card>

      {utilisateur && (
      <Card>
        <CardHeader><CardTitle>Pièce d'identité</CardTitle></CardHeader>
        <CardContent className="grid min-w-0 grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-[minmax(0,0.9fr)_minmax(0,1.1fr)]">
          <div className="min-w-0 space-y-4">
            <div className="space-y-2"><Label>Type de pièce</Label>
              <Select value={watch("type_piece_identite") || utilisateur?.type_piece_identite || ""} onValueChange={(value) => setValue("type_piece_identite", value)}>
                <SelectTrigger><SelectValue placeholder="Facultatif — non renseigné" /></SelectTrigger>
                <SelectContent>{refs("piece_identite").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent>
              </Select>
            </div>
            <div className="space-y-2"><Label>Numéro de pièce</Label><Input {...register("numero_piece_identite")} /></div>
          </div>
          {(watch("type_piece_identite") || utilisateur?.type_piece_identite) === "passeport" ? (
            <div className="min-w-0 space-y-2"><Label>Page principale du passeport</Label>
              <FileUploadVisual label="Page principale du passeport" field="piecePassport" accept="image/*,application/pdf" currentPreview={utilisateur?.piece_identite_page_principale_url || ""} compact={!!utilisateur} onFileChange={(_, f) => setPiecePassportFile(f)} />
            </div>
          ) : (
            <div className="grid min-w-0 grid-cols-1 sm:grid-cols-2 gap-3">
              <div className="min-w-0 space-y-2"><Label>Recto</Label>
                <FileUploadVisual label="Recto de la pièce" field="pieceRecto" accept="image/*,application/pdf" currentPreview={utilisateur?.piece_identite_recto_url || utilisateur?.piece_identite_url || ""} compact={!!utilisateur} onFileChange={(_, f) => setPieceRectoFile(f)} />
              </div>
              <div className="min-w-0 space-y-2"><Label>Verso</Label>
                <FileUploadVisual label="Verso de la pièce" field="pieceVerso" accept="image/*,application/pdf" currentPreview={utilisateur?.piece_identite_verso_url || ""} compact={!!utilisateur} onFileChange={(_, f) => setPieceVersoFile(f)} />
              </div>
            </div>
          )}
        </CardContent>
      </Card>


      )}      <Card>
        <CardHeader><CardTitle>Rôle attribué</CardTitle></CardHeader>
        <CardContent className="space-y-3">
          <div className="space-y-2">
            <Label>Rôle unique du collaborateur *</Label>
            <Select value={selectedRole} onValueChange={setSelectedRole} disabled={!canAssignRoles}>
              <SelectTrigger><SelectValue placeholder="Sélectionner un rôle" /></SelectTrigger>
              <SelectContent>{rolesDisponibles.map((role) => <SelectItem key={role.code} value={role.code}>{role.nom}</SelectItem>)}</SelectContent>
            </Select>
          </div>
          <p className="rounded-md border bg-muted/30 p-3 text-xs text-muted-foreground">Un seul rôle est attribué à chaque collaborateur. Les responsabilités complémentaires se gèrent par permissions individuelles, sans créer d'autres rôles.</p>
          {canAssignRoles && !selectedRole && <p className="text-sm text-destructive">Sélectionnez un rôle officiel.</p>}
        </CardContent>
      </Card>

<Card>
        <CardHeader>
          <CardTitle>{utilisateur ? "Relation RH et Département" : "Couverture géographique"}</CardTitle>
        </CardHeader>
        <CardContent className="grid grid-cols-1 sm:grid-cols-2 gap-4">
          {utilisateur && <div className="space-y-2">
            <Label>Relation RH (facultatif)</Label>
            <Select
              value={watch("relation_rh") || "__none__"}
              onValueChange={(value) => {
                setValue("relation_rh", value === "__none__" ? null : value);
              }}
            >
              <SelectTrigger><SelectValue placeholder="Facultatif — non renseigné" /></SelectTrigger>
              <SelectContent>
                <SelectItem value="__none__">Non renseigné</SelectItem>
                {refs("relation_rh").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}
              </SelectContent>
            </Select>
          </div>}
          {utilisateur && <div className="space-y-2">
            <Label>Département *</Label>
            <Select value={watch("departement") || ""} onValueChange={(value) => {
              setValue("departement", value);
              if (value !== "Commercial" && value !== "Technique") setValue("equipe_id", null);
            }}>
              <SelectTrigger><SelectValue placeholder="Sélectionner" /></SelectTrigger>
              <SelectContent>{departementsEntreprise.map((d) => <SelectItem key={d.id} value={d.nom}>{d.nom}</SelectItem>)}</SelectContent>
            </Select>
          </div>}
          {utilisateur && canManagePayroll && <div className="space-y-2">
            <Label>Salaire de base mensuel (FCFA)</Label>
            <Input type="number" min="0" step="1" {...register("salaire_base")} defaultValue={utilisateur?.salaire_base ?? ""} placeholder="Laisser vide si non salarié" />
          </div>}
          {showEquipe && <div className="space-y-2">
            <Label>Équipe</Label>
            <Select value={watch("equipe_id") || ""} onValueChange={(value) => setValue("equipe_id", value)}>
              <SelectTrigger><SelectValue placeholder="Sélectionner une équipe" /></SelectTrigger>
              <SelectContent>{equipes.map((eq) => <SelectItem key={eq.id} value={eq.id}>{eq.nom}</SelectItem>)}</SelectContent>
            </Select>
          </div>}
          {utilisateur && relationRH === "Prestataire" && canManageCommission && <div className="space-y-2">
            <Label>Taux de commission (FCFA/ha)</Label>
            <Input type="number" step="1" {...register("taux_commission")} placeholder="Ex: 2500" />
          </div>}
          {needsCoverage && <div className="sm:col-span-2 space-y-2">
            <Label>Couverture géographique *</Label>
            <RoleGeographyFields
              role={effectiveRole}
              required
              value={{ districtId: watch("district_id") || utilisateur?.district_id, regionId: watch("region_id") || utilisateur?.region_id, departementId: watch("departement_geo_id") || utilisateur?.departement_geo_id, sousPrefectureId: watch("sous_prefecture_id") || utilisateur?.sous_prefecture_id }}
              className="grid grid-cols-1 gap-3 sm:grid-cols-2"
              onChange={(g) => {
                setValue("district_id", g.districtId || "");
                setValue("region_id", g.regionId || "");
                setValue("departement_geo_id", g.departementId || "");
                setValue("sous_prefecture_id", g.sousPrefectureId || "");
              }}
            />
          </div>}
        </CardContent>
      </Card>

{createdAccount && <div role="status" className="rounded-md border border-amber-500/40 bg-amber-500/5 p-3 text-sm">
        Le compte de connexion est déjà créé. Une étape secondaire a échoué ; cliquez de nouveau sur « Finaliser » pour reprendre sans créer un second compte.
      </div>}
      <div className="flex justify-end gap-4">
        <Button type="button" variant="secondary" onClick={onCancel} disabled={loading}>
          Annuler
        </Button>
        <Button type="submit" disabled={loading}>
          {loading ? "Enregistrement..." : createdAccount ? "Finaliser" : utilisateur ? "Modifier" : "Créer"}
        </Button>
      </div>
    </form>
  );
};

export default UtilisateurFormNew;
