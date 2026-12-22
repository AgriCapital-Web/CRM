import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";
function generateTempPassword() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
  const bytes = new Uint8Array(12); crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => alphabet[b % alphabet.length]).join("") + "!7";
}

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (p: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(p), { headers: { ...corsHeaders, "Content-Type": "application/json" }, status });

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  let step = "init";
  try {
    const admin = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
      { auth: { autoRefreshToken: false, persistSession: false } },
    );

    step = "auth_caller";
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
    if (!token) return json({ error: "Non authentifié", step }, 401);
    const { data: caller } = await admin.auth.getUser(token);
    if (!caller?.user) return json({ error: "Session invalide", step }, 401);
    step = "parse_body";
    const { action, user_id, profile_id, profile_data, update_roles, primary_role, sync_zone, zone_type, zone_id, password, username, email, nom_complet, nom, prenoms, genre, telephone, telephone_indicatif, telephone_local, telephone_principal_whatsapp, telephone_secondaire, telephone_secondaire_local, telephone_secondaire_indicatif, telephone_secondaire_whatsapp, whatsapp, whatsapp_indicatif, whatsapp_local, departement, relation_rh, equipe_id, photo_url, type_piece_identite, numero_piece_identite, piece_identite_url, piece_identite_recto_url, piece_identite_verso_url, piece_identite_page_principale_url, roles, role, actif } = await req.json();
    if (!action
      || (action !== "create_user" && action !== "update_profile" && !user_id)
      || (action === "update_profile" && !profile_id)) {
      return json({ error: "action et identifiant cible obligatoires.", step }, 400);
    }

    if (action === "complete_forced_password_change") {
      if (caller.user.id !== user_id) return json({ error: "Action non autorisée", step }, 403);
      const { data: updated, error: clearError } = await admin
        .from("profiles")
        .update({ password_change_required: false })
        .or(`id.eq.${user_id},user_id.eq.${user_id}`)
        .select("id,user_id,password_change_required");
      if (clearError) return json({ error: clearError.message, step }, 400);
      if (!(updated || []).some((p: any) => p.password_change_required === false)) {
        return json({ error: "Impossible de confirmer la fin du changement de mot de passe.", step }, 500);
      }
      return json({ success: true, action, password_change_required: false });
    }

    const { data: actionAllowed, error: authorizationError } = await admin.rpc("user_can_manage_admin_action", {
      p_actor_user_id: caller.user.id,
      p_target_user_id: user_id || null,
      p_action: action,
    });
    if (authorizationError) {
      return json({ error: "Vérification des autorisations en base impossible.", step }, 500);
    }
    if (actionAllowed !== true) {
      return json({ error: "Permission insuffisante pour cette opération ou ce compte cible.", step }, 403);
    }

    if (action === "create_user") {
      step = "validate_create_user";
      const cleanEmail = String(email ?? "").trim().toLowerCase();
      const cleanUsername = String(username ?? "").trim().toLowerCase();
      const cleanName = String(nom_complet ?? "").trim();
      const requestedRole = typeof role === "string" ? role.trim() : Array.isArray(roles) ? String(roles[0] || "").trim() : "";
      const roleList = requestedRole ? [requestedRole] : [];
      if (!cleanEmail || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail)) return json({ error: "Adresse e-mail valide obligatoire.", step }, 400);
      if (!/^[a-z0-9._-]{2,64}$/.test(cleanUsername)) return json({ error: "Identifiant invalide (2 à 64 caractères : lettres, chiffres, point, tiret et soulignement).", step }, 400);
      if (cleanName.length < 2) return json({ error: "Le nom complet est obligatoire.", step }, 400);
      if (roleList.length !== 1) return json({ error: "Attribuez exactement un rôle à ce compte.", step }, 400);
      const requestedRelationRh = String(relation_rh ?? "Employé").trim();
      const normalizedRelationRh = requestedRelationRh.toLocaleUpperCase("fr-FR");
      if (normalizedRelationRh === "PDG" && roleList[0] !== "pdg") {
        return json({ error: "La fonction PDG doit correspondre au rôle PDG attribué en base.", step }, 400);
      }
      if (normalizedRelationRh === "DG" && roleList[0] !== "dg") {
        return json({ error: "La fonction DG doit correspondre au rôle DG attribué en base.", step }, 400);
      }
      const { data: available, error: usernameError } = await admin.rpc("username_available", { _username: cleanUsername });
      if (usernameError) return json({ error: `Vérification de l'identifiant impossible : ${usernameError.message}`, step }, 400);
      if (available === false) return json({ error: "Cet identifiant est déjà utilisé.", step }, 409);
      const { data: rolesFound, error: rolesLookupError } = await admin.from("app_roles").select("code,actif").in("code", roleList);
      if (rolesLookupError) return json({ error: `Vérification des rôles impossible : ${rolesLookupError.message}`, step }, 400);
      const validRoles = new Set((rolesFound || []).filter((r: any) => r.actif === true).map((r: any) => String(r.code)));
      if (roleList.some((r) => !validRoles.has(r))) return json({ error: "Le rôle sélectionné est inconnu ou inactif.", step }, 400);
      const roleChecks = await Promise.all(roleList.map((role) => admin.rpc("user_can_assign_app_role", {
        p_actor_user_id: caller.user.id,
        p_role_code: role,
      })));
      if (roleChecks.some((check) => check.error)) return json({ error: "Vérification des rôles attribuables impossible.", step }, 500);
      if (roleChecks.some((check) => check.data !== true)) return json({ error: "Un des rôles sélectionnés ne peut pas être attribué par ce compte.", step }, 403);
      const { data: teamAllowed, error: teamValidationError } = await admin.rpc("user_can_assign_team_to_department", {
        p_departement: departement || "",
        p_equipe_id: equipe_id || null,
      });
      if (teamValidationError) return json({ error: "Vérification de l'équipe impossible.", step }, 500);
      if (teamAllowed !== true) return json({ error: "L'équipe sélectionnée est inactive ou incompatible avec le département.", step }, 400);
      const tempPassword = generateTempPassword();
      step = "create_auth_user";
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email: cleanEmail,
        password: tempPassword,
        email_confirm: true,
        user_metadata: { nom_complet: cleanName, nom: String(nom ?? "").trim().toLocaleUpperCase("fr-FR") || null, prenoms: String(prenoms ?? "").trim().toLocaleUpperCase("fr-FR") || null, genre: genre ?? null, username: cleanUsername },
        app_metadata: { crm_provisioned: true },
      });
      if (createError || !created?.user?.id) return json({ error: createError?.message || "Création du compte Auth non confirmée.", step }, 400);
      const authId = created.user.id;
      try {
        step = "create_profile";
        const profilePayload: Record<string, unknown> = {
          id: authId,
          user_id: authId,
          email: cleanEmail,
          nom_complet: cleanName,
          nom: String(nom ?? "").trim().toLocaleUpperCase("fr-FR") || null,
          prenoms: String(prenoms ?? "").trim().toLocaleUpperCase("fr-FR") || null,
          genre: genre ?? null,
          username: cleanUsername,
          telephone: telephone ?? null,
          telephone_indicatif: telephone_indicatif ?? null,
          telephone_local: telephone_local ?? telephone ?? null,
          telephone_principal_whatsapp: telephone_principal_whatsapp === true,
          telephone_secondaire: telephone_secondaire ?? null,
          telephone_secondaire_local: telephone_secondaire_local ?? telephone_secondaire ?? null,
          telephone_secondaire_indicatif: telephone_secondaire_indicatif ?? null,
          telephone_secondaire_whatsapp: telephone_secondaire_whatsapp === true,
          whatsapp: whatsapp ?? null,
          whatsapp_indicatif: whatsapp_indicatif ?? null,
          whatsapp_local: whatsapp_local ?? null,
          departement: departement ?? null,
          relation_rh: requestedRelationRh,
          taux_commission: null,
          salaire_base: null,
          district_id: null,
          region_id: null,
          equipe_id: equipe_id ?? null,
          photo_url: photo_url ?? null,
          type_piece_identite: type_piece_identite ?? null,
          numero_piece_identite: numero_piece_identite ?? null,
          piece_identite_url: piece_identite_url ?? piece_identite_recto_url ?? null,
          piece_identite_recto_url: piece_identite_recto_url ?? piece_identite_url ?? null,
          piece_identite_verso_url: piece_identite_verso_url ?? null,
          piece_identite_page_principale_url: piece_identite_page_principale_url ?? null,
          poste: requestedRole,
          actif: true,
          type_compte: "interne",
          password_change_required: true,
        };
        const { error: profileError } = await admin.from("profiles").upsert(profilePayload, { onConflict: "id" });
        if (profileError) throw new Error("Profil : " + profileError.message);
        step = "assign_roles";
        const { error: roleError } = await admin.rpc("admin_set_user_roles_with_primary_authorized", {
          p_user_id: authId,
          p_roles: roleList,
          p_primary_role: requestedRole,
          p_actor_user_id: caller.user.id,
        });
        if (roleError) throw new Error("Attribution du rôle : " + roleError.message);
        step = "verify_created_account";
        const [{ data: profileCheck, error: profileCheckError }, { data: roleCheck, error: roleCheckError }] = await Promise.all([
          admin.from("profiles").select("id,user_id,actif,password_change_required").eq("user_id", authId).maybeSingle(),
          admin.from("user_roles").select("role").eq("user_id", authId),
        ]);
        if (profileCheckError) throw new Error("Vérification du profil : " + profileCheckError.message);
        if (roleCheckError) throw new Error("Vérification du rôle : " + roleCheckError.message);
        if (!profileCheck || profileCheck.actif !== true || profileCheck.password_change_required !== true || (roleCheck || []).length !== 1 || roleCheck[0].role !== requestedRole) {
          throw new Error("Le compte, son activation, son obligation de changement de mot de passe ou son rôle unique n'a pas été confirmé.");
        }
        return json({ success: true, action, user_id: authId, role: requestedRole, actif: true, password_change_required: true, temp_password: tempPassword });
      } catch (error) {
        await admin.from("user_roles").delete().eq("user_id", authId).catch(() => {});
        await admin.from("profiles").delete().eq("user_id", authId).catch(() => {});
        await admin.auth.admin.deleteUser(authId).catch(() => {});
        throw error;
      }
    }

    if (action === "update_profile") {
      step = "update_profile";
      const targetProfileId = String(profile_id || "").trim();
      const profileData = profile_data && typeof profile_data === "object" && !Array.isArray(profile_data)
        ? { ...(profile_data as Record<string, unknown>) }
        : null;
      if (!targetProfileId || !profileData) {
        return json({ error: "Identifiant du profil et données de modification obligatoires.", step }, 400);
      }

      const { data: targetProfile, error: targetProfileError } = await admin
        .from("profiles").select("*").eq("id", targetProfileId).maybeSingle();
      if (targetProfileError) return json({ error: targetProfileError.message, step: "load_profile" }, 400);
      if (!targetProfile || targetProfile.type_compte !== "interne") {
        return json({ error: "Profil interne introuvable.", step: "load_profile" }, 404);
      }

      const targetAuthId = targetProfile.user_id ? String(targetProfile.user_id) : null;
      const authorizationTargetId = targetAuthId || targetProfile.id;
      const { data: allowed, error: permissionError } = await admin.rpc("user_can_manage_admin_action", {
        p_actor_user_id: caller.user.id,
        p_target_user_id: authorizationTargetId,
        p_action: "update_profile",
      });
      if (permissionError) return json({ error: permissionError.message, step: "authorize_profile_update" }, 400);
      if (allowed !== true) return json({ error: "Permission insuffisante pour modifier cette fiche utilisateur.", step: "authorize_profile_update" }, 403);

      const nextEmail = String(profileData.email ?? targetProfile.email ?? "").trim().toLowerCase();
      const nextUsername = String(profileData.username ?? targetProfile.username ?? "").trim().toLowerCase();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(nextEmail)) {
        return json({ error: "Adresse e-mail invalide.", step: "validate_profile_email" }, 400);
      }
      if (!/^[a-z0-9._-]{2,64}$/.test(nextUsername)) {
        return json({ error: "Identifiant invalide (2 à 64 caractères : lettres, chiffres, . _ -).", step: "validate_profile_username" }, 400);
      }
      profileData.email = nextEmail;
      profileData.username = nextUsername;

      let authTarget: any = null;
      let previousMetadata: Record<string, unknown> = {};
      if (targetAuthId) {
        const { data: authData, error: authError } = await admin.auth.admin.getUserById(targetAuthId);
        if (authError || !authData?.user) return json({ error: "Compte Auth associé introuvable.", step: "load_auth_user" }, 404);
        authTarget = authData.user;
        previousMetadata = (authTarget.user_metadata || {}) as Record<string, unknown>;
        const authPayload: Record<string, unknown> = {
          user_metadata: { ...previousMetadata, username: nextUsername },
        };
        if (String(authTarget.email || "").toLowerCase() !== nextEmail || !authTarget.email_confirmed_at) {
          authPayload.email = nextEmail;
          authPayload.email_confirm = true;
        }
        const { error: authUpdateError } = await admin.auth.admin.updateUserById(targetAuthId, authPayload);
        if (authUpdateError) return json({ error: authUpdateError.message, step: "sync_auth_identity" }, 400);
      }

      const { data: updatedProfile, error: updateError } = await admin.rpc("admin_update_user_profile_authorized", {
        p_profile_id: targetProfileId,
        p_profile_data: profileData,
        p_actor_user_id: caller.user.id,
        p_update_roles: update_roles === true && Boolean(targetAuthId),
        p_primary_role: update_roles === true && targetAuthId ? String(primary_role || "") : null,
        p_sync_zone: sync_zone === true && Boolean(targetAuthId),
        p_zone_type: sync_zone === true && targetAuthId ? (zone_type ? String(zone_type) : null) : null,
        p_zone_id: sync_zone === true && targetAuthId && zone_id ? String(zone_id) : null,
      });
      if (updateError) {
        if (authTarget && targetAuthId) {
          const { error: rollbackAuthError } = await admin.auth.admin.updateUserById(targetAuthId, {
            email: authTarget.email || undefined,
            email_confirm: true,
            user_metadata: previousMetadata,
          });
          if (rollbackAuthError) {
            return json({ error: updateError.message + " La restauration de l'identité Auth doit être vérifiée : " + rollbackAuthError.message, step: "rollback_auth_identity" }, 500);
          }
        }
        return json({ error: updateError.message, step: "persist_profile" }, 400);
      }

      const { data: verifiedProfile, error: verifyProfileError } = await admin.from("profiles")
        .select("id,user_id,email,username,telephone_principal_whatsapp,telephone_whatsapp,telephone_secondaire_whatsapp,equipe_id,departement,relation_rh,salaire_base,district_id,region_id")
        .eq("id", targetProfileId).maybeSingle();
      const profileMismatch = !verifiedProfile
        || String(verifiedProfile.email || "").toLowerCase() !== nextEmail
        || String(verifiedProfile.username || "").toLowerCase() !== nextUsername
        || verifiedProfile.telephone_principal_whatsapp !== Boolean(profileData.telephone_principal_whatsapp ?? profileData.telephone_whatsapp ?? targetProfile.telephone_principal_whatsapp ?? targetProfile.telephone_whatsapp)
        || verifiedProfile.telephone_whatsapp !== verifiedProfile.telephone_principal_whatsapp
        || verifiedProfile.telephone_secondaire_whatsapp !== Boolean(profileData.telephone_secondaire_whatsapp ?? targetProfile.telephone_secondaire_whatsapp);
      if (verifyProfileError || profileMismatch) {
        if (authTarget && targetAuthId) {
          await admin.auth.admin.updateUserById(targetAuthId, {
            email: authTarget.email || undefined,
            email_confirm: true,
            user_metadata: previousMetadata,
          });
        }
        return json({ error: verifyProfileError?.message || "La vérification des champs enregistrés a échoué.", step: "verify_profile" }, 500);
      }

      if (targetAuthId) {
        const { data: verifiedAuth, error: verifyAuthError } = await admin.auth.admin.getUserById(targetAuthId);
        if (verifyAuthError || !verifiedAuth?.user
          || String(verifiedAuth.user.email || "").toLowerCase() !== nextEmail
          || String(verifiedAuth.user.user_metadata?.username || "").toLowerCase() !== nextUsername
          || !verifiedAuth.user.email_confirmed_at) {
          await admin.auth.admin.updateUserById(targetAuthId, {
            email: authTarget.email || undefined,
            email_confirm: true,
            user_metadata: previousMetadata,
          });
          return json({ error: verifyAuthError?.message || "La synchronisation du compte de connexion n'a pas été confirmée.", step: "verify_auth_identity" }, 500);
        }
      }

      return json({
        success: true,
        action,
        profile_id: targetProfileId,
        user_id: targetAuthId,
        email: verifiedProfile.email,
        username: verifiedProfile.username,
        telephone_principal_whatsapp: verifiedProfile.telephone_principal_whatsapp,
        telephone_whatsapp: verifiedProfile.telephone_whatsapp,
        telephone_secondaire_whatsapp: verifiedProfile.telephone_secondaire_whatsapp,
        equipe_id: verifiedProfile.equipe_id,
        departement: verifiedProfile.departement,
        relation_rh: verifiedProfile.relation_rh,
        salaire_base: verifiedProfile.salaire_base,
        district_id: verifiedProfile.district_id,
        region_id: verifiedProfile.region_id,
        database_verified: true,
        auth_verified: Boolean(targetAuthId),
      });
    }

    if (action === "set_active") {
      step = "set_active";
      if (typeof actif !== "boolean") return json({ error: "Le statut actif doit être un booléen.", step }, 400);
      const { data: updatedProfiles, error: updateError } = await admin.rpc("admin_set_profile_active_authorized", {
        p_user_id: user_id,
        p_actif: actif,
        p_actor_user_id: caller.user.id,
      });
      if (updateError) return json({ error: updateError.message, step }, 400);
      const persisted = (updatedProfiles ?? []).find((p: any) => p.user_id === user_id || p.profile_id === user_id);
      if (!persisted) return json({ error: "Aucun profil correspondant à ce compte n'a été modifié.", step }, 404);
      if (persisted.actif !== actif) return json({ error: "Le statut du compte n'a pas été enregistré correctement.", step }, 500);
      return json({ success: true, action, user_id, actif: persisted.actif, profile_id: persisted.profile_id });
    }

    if (action === "set_password") {
      step = "set_password";
      if (typeof password !== "string" || password.length === 0) return json({ error: "Saisissez le nouveau mot de passe.", step }, 400);
      const { data: target, error: targetError } = await admin.auth.admin.getUserById(user_id);
      if (targetError || !target?.user) return json({ error: "Compte utilisateur introuvable.", step }, 404);
      const { error: passwordError } = await admin.auth.admin.updateUserById(user_id, { password });
      if (passwordError) return json({ error: passwordError.message, step }, 400);
      const { data: updatedProfiles, error: flagError } = await admin
        .from("profiles")
        .update({ password_change_required: true })
        .or(`id.eq.${user_id},user_id.eq.${user_id}`)
        .select("id,user_id,password_change_required");
      if (flagError) return json({ error: `Mot de passe modifié, mais obligation de changement non enregistrée: ${flagError.message}`, step: "set_password_flag" }, 400);
      if (!(updatedProfiles || []).some((p: any) => p.password_change_required === true)) return json({ error: "Mot de passe modifié, mais le profil ne permet pas d'enregistrer le changement obligatoire.", step: "verify_password_flag" }, 500);
      return json({ success: true, action, password_change_required: true });
    }

    if (action === "set_username") {
      step = "set_username";
      if (await denyNonPdgGovernanceTarget(user_id)) return json({ error: "Seul le PDG peut modifier les accès d’un compte PDG.", step }, 403);
      const clean = String(username ?? "").trim().toLowerCase();
      if (!/^[a-zA-Z0-9._-]{3,30}$/.test(clean)) {
        return json({ error: "Identifiant invalide (3 à 30 caractères : lettres, chiffres, . _ -)", step }, 400);
      }
      const { data: authTarget, error: authError } = await admin.auth.admin.getUserById(user_id);
      if (authError || !authTarget?.user) return json({ error: "Compte utilisateur introuvable.", step }, 404);
      const authId = authTarget.user.id;
      const { data: targetProfile, error: profileError } = await admin.from("profiles").select("id,user_id,username").or("id.eq." + authId + ",user_id.eq." + authId).limit(1).maybeSingle();
      if (profileError) return json({ error: profileError.message, step }, 400);
      if (!targetProfile) return json({ error: "Profil associé au compte introuvable.", step }, 404);
      const { data: matches, error: duplicateError } = await admin.from("profiles").select("id,user_id,username").ilike("username", clean);
      if (duplicateError) return json({ error: duplicateError.message, step }, 400);
      if ((matches || []).some((p: any) => p.id !== targetProfile.id && p.user_id !== authId)) return json({ error: "Cet identifiant est déjà utilisé", step }, 409);
      const { error: profileUpdateError } = await admin.rpc("admin_update_username_authorized", {
        p_user_id: authId,
        p_username: clean,
        p_actor_user_id: caller.user.id,
      });
      if (profileUpdateError) return json({ error: profileUpdateError.message, step }, 400);
      const { error: requestUpdateError } = await admin.from("account_requests").update({ username: clean }).eq("auth_user_id", authId);
      if (requestUpdateError) return json({ error: "Identifiant modifié dans le profil, mais synchronisation de la demande impossible: " + requestUpdateError.message, step }, 400);
      const { data: authUpdated, error: metadataError } = await admin.auth.admin.updateUserById(authId, { user_metadata: { ...(authTarget.user.user_metadata || {}), username: clean } });
      if (metadataError) return json({ error: "Identifiant modifié dans le profil, mais synchronisation Auth impossible: " + metadataError.message, step }, 400);
      const { data: verifyProfile, error: verifyError } = await admin.from("profiles").select("username").eq("id", targetProfile.id).maybeSingle();
      if (verifyError || verifyProfile?.username !== clean || authUpdated.user?.user_metadata?.username !== clean) return json({ error: "La synchronisation de l’identifiant n’a pas été confirmée.", step: "verify_username" }, 500);
      return json({ success: true, action, username: clean, user_id: authId });
    }

    if (action === "set_roles") {
      step = "set_role";
      const requestedRole = typeof role === "string" ? role.trim() : Array.isArray(roles) ? String(roles[0] || "").trim() : "";
      if (!requestedRole || (Array.isArray(roles) && roles.length > 1)) return json({ error: "Un seul rôle doit être attribué à chaque utilisateur.", step }, 400);
      step = "resolve_user";
      let authId: string | null = null;
      const { data: direct } = await admin.auth.admin.getUserById(user_id);
      if (direct?.user) authId = direct.user.id;
      if (!authId) {
        const { data: prof } = await admin.from("profiles").select("user_id").eq("id", user_id).maybeSingle();
        if (prof?.user_id) {
          const { data: viaProfile } = await admin.auth.admin.getUserById(prof.user_id);
          if (viaProfile?.user) authId = viaProfile.user.id;
        }
      }
      if (!authId) return json({ error: "Ce profil n'a pas de compte de connexion actif. Créez d'abord son accès.", step }, 404);
      const { data: roleAllowed, error: roleCheckError } = await admin.rpc("user_can_assign_app_role", {
        p_actor_user_id: caller.user.id,
        p_role_code: requestedRole,
      });
      if (roleCheckError) return json({ error: "Vérification du rôle attribuable impossible.", step }, 500);
      if (roleAllowed !== true) return json({ error: "Ce rôle ne peut pas être attribué par ce compte.", step }, 403);
      step = "save_single_role";
      const { error: saveError } = await admin.rpc("admin_set_user_roles_with_primary_authorized", {
        p_user_id: authId,
        p_roles: [requestedRole],
        p_primary_role: requestedRole,
        p_actor_user_id: caller.user.id,
      });
      if (saveError) return json({ error: saveError.message, step }, 400);
      step = "verify_single_role";
      const { data: check, error: checkError } = await admin.from("user_roles").select("role").eq("user_id", authId);
      if (checkError) return json({ error: checkError.message, step }, 400);
      if ((check || []).length !== 1 || check[0].role !== requestedRole) {
        return json({ error: "Le rôle unique n'a pas été enregistré correctement.", step }, 500);
      }
      const { data: activatedProfiles, error: activeError } = await admin.rpc("admin_set_profile_active_authorized", {
        p_user_id: authId,
        p_actif: true,
        p_actor_user_id: caller.user.id,
      });
      if (activeError) return json({ error: activeError.message, step }, 400);
      if (!(activatedProfiles ?? []).some((p: any) => p.actif === true)) return json({ error: "Le statut actif du compte n'a pas été confirmé.", step }, 500);
      return json({ success: true, action, role: requestedRole });
    }

    if (action === "delete_user") {
      step = "delete_user";
      if (user_id === caller.user.id) {
        return json({ error: "Impossible de supprimer votre propre compte", step }, 400);
      }
      await admin.from("user_roles").delete().eq("user_id", user_id);
      await admin.from("account_requests").delete().eq("auth_user_id", user_id);
      await admin.from("profiles").delete().eq("id", user_id);
      const { error } = await admin.auth.admin.deleteUser(user_id);
      if (error) return json({ error: error.message, step }, 400);
      return json({ success: true, action });
    }

    return json({ error: `Action inconnue: ${action}`, step }, 400);
  } catch (e) {
    console.error("admin-manage-user error", step, e);
    return json({ error: (e as Error).message, step }, 500);
  }
});
