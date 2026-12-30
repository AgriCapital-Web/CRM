import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";
function generateTempPassword() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
  const bytes = new Uint8Array(12); crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => alphabet[b % alphabet.length]).join("") + "!7";
}

const formatPersonName = (lastName?: string | null, _givenNames?: string | null, legacyFullName?: string | null) => {
  const parts = String(legacyFullName || "").trim().split(/\s+/).filter(Boolean);
  const surname = String(lastName || parts[parts.length - 1] || "").trim();
  return surname ? surname.toLocaleUpperCase("fr-FR") : "Utilisateur";
};

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-agricapital-account-secret",
};
const json = (p: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(p), { headers: { ...corsHeaders, "Content-Type": "application/json" }, status });

const decodeBase64 = (value: string) => Uint8Array.from(atob(value), (char) => char.charCodeAt(0));
async function deriveRequestPasswordKey(serviceRoleKey: string): Promise<CryptoKey> {
  const material = new TextEncoder().encode(`AgriCapital/account-request-password/v1:${serviceRoleKey}`);
  const digest = await crypto.subtle.digest("SHA-256", material);
  return crypto.subtle.importKey("raw", digest, { name: "AES-GCM" }, false, ["decrypt"]);
}
async function decryptRequestPassword(ciphertext: string, iv: string, serviceRoleKey: string): Promise<string> {
  const key = await deriveRequestPasswordKey(serviceRoleKey);
  const plaintext = await crypto.subtle.decrypt({ name: "AES-GCM", iv: decodeBase64(iv) }, key, decodeBase64(ciphertext));
  return new TextDecoder().decode(plaintext);
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });

  let step = "init";
  const logs: string[] = [];
  const log = (m: string) => { logs.push(`[${new Date().toISOString()}] ${m}`); console.log("approve-account-request", m); };

  try {
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!serviceRoleKey) return json({ error: "Configuration sécurisée indisponible.", step }, 500);
    const admin = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      serviceRoleKey,
      { auth: { autoRefreshToken: false, persistSession: false } },
    );

    step = "parse_body";
    const lockPendingAuthUser = async (targetUserId: string) => {
      const { data: locked, error: lockError } = await admin.auth.admin.updateUserById(targetUserId, { ban_duration: "876000h" });
      const bannedUntil = (locked?.user as any)?.banned_until;
      if (lockError || !bannedUntil || new Date(bannedUntil).getTime() <= Date.now()) {
        throw new Error(`Blocage de connexion avant approbation impossible : ${lockError?.message ?? "ban Auth non confirmé"}`);
      }
      log(`connexion Auth bloquée jusqu'à l'approbation: ${targetUserId}`);
    };
    const body = await req.json();
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "").trim();
    const internalHeader = (req.headers.get("x-agricapital-account-secret") ?? "").trim();
    const { data: expectedInternalSecret, error: internalSecretError } = await admin.rpc("notification_get_internal_secret");
    const isInternal = !internalSecretError && typeof expectedInternalSecret === "string"
      && internalHeader.length > 0 && internalHeader === expectedInternalSecret;
    let callerUserId = "";

    step = "auth_caller";
    if (isInternal) {
      callerUserId = String(body?.actor_user_id ?? "").trim();
      if (!callerUserId) return json({ error: "acteur PDG requis pour l'approbation interne", step, logs }, 400);
      const { data: actor, error: actorError } = await admin.auth.admin.getUserById(callerUserId);
      if (actorError || !actor?.user) return json({ error: "Acteur d'approbation introuvable", step, logs }, 401);
      log(`internal approval requested by authorized actor=${callerUserId}`);
    } else {
      if (!token) return json({ error: "Non authentifié", step, logs }, 401);
      const { data: caller } = await admin.auth.getUser(token);
      if (!caller?.user) return json({ error: "Session invalide", step, logs }, 401);
      callerUserId = caller.user.id;
      log(`caller=${callerUserId}`);
    }

    const { data: canManageRequests, error: permissionError } = await admin.rpc("crm_user_has_app_permission", {
      _user_id: callerUserId,
      _required_code: "parametres.manage_users",
    });
    if (permissionError) {
      return json({ error: `Vérification des permissions impossible: ${permissionError.message}`, step, logs }, 500);
    }
    if (canManageRequests !== true) {
      return json({ error: "Accès réservé aux utilisateurs autorisés à gérer les comptes.", step, logs }, 403);
    }

    const { request_id, action, role, motif_rejet } = body;
    if (!request_id || !action) return json({ error: "request_id et action requis", step, logs }, 400);
    log(`action=${action} request_id=${request_id} role=${role ?? "(défaut)"}`);

    step = "load_request";
    const { data: reqRow, error: reqErr } = await admin
      .from("account_requests").select("*").eq("id", request_id).maybeSingle();
    if (reqErr) return json({ error: reqErr.message, step, logs }, 400);
    if (!reqRow) return json({ error: "Demande introuvable", step, logs }, 404);
    if (action === "approve" && reqRow.statut === "approuve") {
      if (reqRow.contract_required === true && reqRow.contract_generation_status !== "finalized") {
        step = "resume_contract_finalization";
        const secretResult = await admin.rpc("notification_get_internal_secret");
        if (secretResult.error || typeof secretResult.data !== "string" || !secretResult.data) {
          return json({ error: "Secret interne indisponible pour reprendre la finalisation du contrat.", step, logs }, 500);
        }
        const finalizeResponse = await fetch(`${Deno.env.get("SUPABASE_URL")}/functions/v1/contract-workflow`, {
          method: "POST",
          headers: { Authorization: `Bearer ${serviceRoleKey}`, apikey: serviceRoleKey, "Content-Type": "application/json", "x-agricapital-account-secret": secretResult.data },
          body: JSON.stringify({ action: "finalize_account_request", request_id, actor_user_id: callerUserId }),
        });
        const finalizeResult = await finalizeResponse.json().catch(() => ({}));
        if (!finalizeResponse.ok || finalizeResult?.success !== true) {
          return json({ error: String(finalizeResult?.error || "Finalisation du contrat impossible."), step, contract: finalizeResult, logs }, 500);
        }
      }
      if (reqRow.auth_user_id) {
        const { data: resumedUser, error: resumeError } = await admin.auth.admin.updateUserById(reqRow.auth_user_id, { ban_duration: "none" });
        if (resumeError || (resumedUser?.user as any)?.banned_until) {
          return json({ error: "La demande est approuvée, mais la réouverture de la connexion reste à vérifier.", step: "resume_unlock", logs }, 500);
        }
      }
      return json({ success: true, resumed: true, user_id: reqRow.auth_user_id, request_status: "approuve", contract_finalized: reqRow.contract_required !== true || reqRow.contract_generation_status === "finalized", logs });
    }
    if (action === "approve" && reqRow.statut !== "en_attente") {
      return json({ error: "Seule une demande en attente peut être approuvée.", step, logs }, 409);
    }

    if (action === "delete") {
      step = "delete";
      if (reqRow.auth_user_id && reqRow.statut !== "approuve") {
        await admin.auth.admin.deleteUser(reqRow.auth_user_id).catch(() => {});
      }
      const { error } = await admin.from("account_requests").delete().eq("id", request_id);
      if (error) return json({ error: error.message, step, logs }, 400);
      return json({ success: true, deleted: true, logs });
    }

    if (action === "reject") {
      step = "reject";
      const { error: credentialDeleteError } = await admin.from("account_request_credentials").delete().eq("request_id", request_id);
      if (credentialDeleteError) return json({ error: "Nettoyage du mot de passe en attente impossible.", step, logs }, 500);
      if (reqRow.auth_user_id) {
        await admin.auth.admin.deleteUser(reqRow.auth_user_id).catch(() => {});
        await admin.from("profiles").delete().eq("id", reqRow.auth_user_id);
      }
      const { error } = await admin.from("account_requests").update({
        statut: "rejete",
        motif_rejet: motif_rejet ?? null,
        traite_par: callerUserId,
        traite_le: new Date().toISOString(),
      }).eq("id", request_id);
      if (error) return json({ error: error.message, step, logs }, 400);
      return json({ success: true, rejected: true, logs });
    }

    if (action !== "approve") return json({ error: `Action inconnue: ${action}`, step, logs }, 400);

    // Le rôle attribué est vérifié dans le catalogue actif de la base,
    // sans liste de rôles codée en dur. Les rôles de gouvernance restent protégés.
    const LEGACY_ROLE_MAP: Record<string, string> = {
      superviseur_tc: "responsable_commercial",
      responsable_zone: "responsable_district",
      responsable_technique_agronomique: "responsable_technique_agronomique",
      chef_equipe: "chef_equipe_commercial",
      assistant: "assistant_administratif",
      assistante: "assistant_administratif",
      secretaire: "assistant_administratif",
      raf: "comptable",
    };
    const requested = String(role || reqRow.role_souhaite || "").trim();
    const finalRole = LEGACY_ROLE_MAP[requested] ?? requested;
    if (!finalRole) return json({ error: "Aucun rôle à attribuer", step: "resolve_role", logs }, 400);
    step = "validate_role_catalog";
    const { data: roleRecord, error: roleCatalogError } = await admin
      .from("app_roles")
      .select("code,actif,niveau_couverture")
      .eq("code", finalRole)
      .eq("actif", true)
      .maybeSingle();
    if (roleCatalogError) return json({ error: `Vérification du rôle impossible: ${roleCatalogError.message}`, step, logs }, 500);
    if (!roleRecord) return json({ error: `Le rôle choisi n'existe pas ou n'est pas actif: ${finalRole}`, step, logs }, 400);

    const { data: canAssignRole, error: assignRolePermissionError } = await admin.rpc("user_can_assign_app_role", {
      p_actor_user_id: callerUserId,
      p_role_code: finalRole,
    });
    if (assignRolePermissionError) return json({ error: "Vérification du rôle attribuable impossible.", step, logs }, 500);
    if (canAssignRole !== true) return json({ error: "Ce rôle ne peut pas être attribué par votre compte.", step, logs }, 403);

    const { data: canCreateAccount, error: createPermissionError } = await admin.rpc("user_can_manage_admin_action", {
      p_actor_user_id: callerUserId,
      p_target_user_id: reqRow.auth_user_id || null,
      p_action: "create_user",
    });
    if (createPermissionError) return json({ error: "Vérification de la permission de création impossible.", step, logs }, 500);
    if (canCreateAccount !== true) return json({ error: "Permission de création de compte insuffisante.", step, logs }, 403);

    let userId: string | null = reqRow.auth_user_id;
    let tempPassword: string | null = null;
    let applicantPassword: string | null = null;
    const { data: pendingCredential, error: pendingCredentialError } = await admin
      .from("account_request_credentials")
      .select("encrypted_password,password_iv")
      .eq("request_id", request_id)
      .maybeSingle();
    if (pendingCredentialError) return json({ error: "Impossible de récupérer le mot de passe sécurisé de la demande.", step, logs }, 500);
    if (pendingCredential) {
      try {
        applicantPassword = await decryptRequestPassword(pendingCredential.encrypted_password, pendingCredential.password_iv, serviceRoleKey);
      } catch {
        return json({ error: "Le mot de passe sécurisé de cette demande ne peut pas être déchiffré. La demande reste en attente.", step: "decrypt_pending_password", logs }, 500);
      }
    }

    // La validation du PDG/administrateur constitue la validation du compte :
    // aucune confirmation email séparée n'est demandée à l'utilisateur.
    if (userId) {
      step = "confirm_email_on_approval";
      const { data: existingUser, error: existingUserError } = await admin.auth.admin.getUserById(userId);
      if (existingUserError || !existingUser?.user) {
        return json({ error: "Compte d'authentification introuvable.", step, logs }, 404);
      }
      const requestMarkerMatches =
        existingUser.user.user_metadata?.crm_provisioning_flow === "account_request"
        && String(existingUser.user.user_metadata?.crm_provisioning_request_id ?? "") === String(request_id);
      if (existingUser.user.app_metadata?.crm_provisioned !== true && !requestMarkerMatches) {
        return json({ error: "Ce compte Auth n’a pas été créé par le circuit autorisé du CRM. Il ne peut pas être rattaché à une demande.", step, logs }, 403);
      }
      await lockPendingAuthUser(userId);
      if (existingUser.user.app_metadata?.crm_provisioned !== true) {
        const { data: provisioned, error: provisionError } = await admin.auth.admin.updateUserById(userId, {
          app_metadata: { ...(existingUser.user.app_metadata ?? {}), crm_provisioned: true },
        });
        if (provisionError || provisioned?.user?.app_metadata?.crm_provisioned !== true) {
          return json({ error: `Marqueur sécurisé CRM non confirmé : ${provisionError?.message ?? "marqueur absent"}`, step: "mark_crm_provisioned", logs }, 400);
        }
      }
      if (applicantPassword) {
        const { error: passwordUpdateError } = await admin.auth.admin.updateUserById(userId, { password: applicantPassword });
        if (passwordUpdateError) return json({ error: `Enregistrement du mot de passe choisi impossible: ${passwordUpdateError.message}`, step, logs }, 400);
      }
      if (!existingUser.user.email_confirmed_at) {
        const { data: confirmedUser, error: confirmError } = await admin.auth.admin.updateUserById(userId, {
          email_confirm: true,
        });
        if (confirmError) {
          return json({ error: `Impossible de confirmer l'email lors de l'approbation : ${confirmError.message}`, step, logs }, 400);
        }
        if (!confirmedUser.user.email_confirmed_at) {
          return json({ error: "La confirmation email n'a pas été enregistrée.", step, logs }, 500);
        }
        log(`email confirmé par l'approbation administrative: ${userId}`);
      }
    }



    if (!userId) {
      step = "find_existing_auth_user";
      const { data: list } = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
      const existing = list?.users?.find((u) => (u.email ?? "").toLowerCase() === String(reqRow.email).toLowerCase());
      if (existing) {
        const requestMarkerMatches =
          existing.user_metadata?.crm_provisioning_flow === "account_request"
          && String(existing.user_metadata?.crm_provisioning_request_id ?? "") === String(request_id);
        if (existing.app_metadata?.crm_provisioned !== true && !requestMarkerMatches) {
          return json({ error: "Une identité Auth existe déjà pour cette adresse sans lien sécurisé avec cette demande. Vérification administrative requise.", step, logs }, 409);
        }
        userId = existing.id;
        await lockPendingAuthUser(userId);
        if (existing.app_metadata?.crm_provisioned !== true) {
          const { data: provisioned, error: provisionError } = await admin.auth.admin.updateUserById(userId, {
            app_metadata: { ...(existing.app_metadata ?? {}), crm_provisioned: true },
          });
          if (provisionError || provisioned?.user?.app_metadata?.crm_provisioned !== true) {
            return json({ error: `Marqueur sécurisé CRM non confirmé : ${provisionError?.message ?? "marqueur absent"}`, step: "mark_crm_provisioned", logs }, 400);
          }
        }
        if (applicantPassword) {
          const { error: passwordUpdateError } = await admin.auth.admin.updateUserById(userId, { password: applicantPassword, email_confirm: true });
          if (passwordUpdateError) return json({ error: `Enregistrement du mot de passe choisi impossible: ${passwordUpdateError.message}`, step, logs }, 400);
        }
        log(`compte Auth préalablement provisionné réutilisé: ${userId}`);
      } else {
        step = "create_auth_user";
        if (!applicantPassword) tempPassword = generateTempPassword();
        const { data: created, error: cErr } = await admin.auth.admin.createUser({
          email: reqRow.email,
          password: applicantPassword ?? tempPassword!,
          email_confirm: true,
          user_metadata: {
            nom_complet: reqRow.nom_complet,
            nom: reqRow.nom,
            prenoms: reqRow.prenoms,
            genre: reqRow.genre ?? null,
            username: reqRow.username ?? undefined,
            crm_provisioning_flow: "account_request",
            crm_provisioning_request_id: String(request_id),
          },
          app_metadata: { crm_provisioned: true },
          ban_duration: "876000h",
        });
        if (cErr) return json({ error: cErr.message, step, logs }, 400);
        userId = created.user!.id;
        const { data: provisionedUser, error: provisionMetadataError } = await admin.auth.admin.updateUserById(userId, {
          app_metadata: { ...(created.user!.app_metadata ?? {}), crm_provisioned: true },
        });
        if (provisionMetadataError || provisionedUser?.user?.app_metadata?.crm_provisioned !== true) {
          return json({
            error: `Compte Auth créé, mais le marqueur sécurisé CRM n'a pas pu être confirmé : ${provisionMetadataError?.message ?? "marqueur absent"}`,
            step: "mark_crm_provisioned",
            logs,
          }, 400);
        }
        log(`compte auth créé et provisionné: ${userId}`);
      }
    }

    if (!userId) return json({ error: "Identité Auth absente après vérification de la demande.", step, logs }, 500);

    // Toute approbation explicite confirme l'adresse email, quel que soit
    // le chemin suivi (compte déjà lié, compte retrouvé par email ou nouvel Auth).
    step = "finalize_email_confirmation";
    const { data: finalEmailConfirmation, error: finalEmailConfirmationError } =
      await admin.auth.admin.updateUserById(userId, { email_confirm: true });
    if (finalEmailConfirmationError) {
      return json({
        error: `Impossible de confirmer l'adresse email avant l'activation : ${finalEmailConfirmationError.message}`,
        step,
        logs,
      }, 400);
    }
    if (!finalEmailConfirmation?.user?.email_confirmed_at) {
      return json({
        error: "La confirmation de l'adresse email n'a pas pu être vérifiée. L'approbation et l'activation sont interrompues.",
        step,
        logs,
      }, 500);
    }
    log(`confirmation email vérifiée avant activation: ${userId}`);

    try {
      await lockPendingAuthUser(userId);
    } catch (lockError) {
      return json({ error: (lockError as Error).message, step: "lock_pending_auth_access", logs }, 500);
    }
    if (pendingCredential) {
      const { error: credentialDeleteError } = await admin.from("account_request_credentials").delete().eq("request_id", request_id);
      if (credentialDeleteError) return json({ error: "Le compte est prêt, mais le nettoyage sécurisé du mot de passe doit être relancé avant de poursuivre.", step: "cleanup_password", logs }, 500);
    }

    // Le compte Auth peut exister avant la validation administrative (signature électronique).
    // Le rattacher à la demande en attente avant la synchronisation du profil.
    // Ce rattachement ne valide pas la demande : rôle, zone et activation restent soumis
    // à l'approbation explicite ci-dessous.
    step = "link_request_auth_user";
    if (!userId) {
      return json({ error: "Identité Auth absente après vérification de la demande.", step, logs }, 500);
    }
    const { data: linkedRequest, error: requestLinkError } = await admin
      .from("account_requests")
      .update({ auth_user_id: userId })
      .eq("id", request_id)
      .eq("statut", "en_attente")
      .select("id,auth_user_id")
      .maybeSingle();
    if (requestLinkError) {
      return json({ error: `Rattachement du compte Auth à la demande impossible : ${requestLinkError.message}`, step, logs }, 400);
    }
    if (!linkedRequest || linkedRequest.auth_user_id !== userId) {
      return json({ error: "La demande n'est plus en attente ou un autre compte lui est déjà rattaché. Aucune approbation n'a été effectuée.", step, logs }, 409);
    }
    log(`demande reliée au compte Auth vérifié: ${userId}`);

    step = "copy_identity_documents";
    const copyIdentityDocument = async (sourcePath: string | null, side: string) => {
      if (!sourcePath) return null;
      const { data: file, error: downloadError } = await admin.storage.from("account-request-photos").download(sourcePath);
      if (downloadError || !file) throw new Error(`Téléchargement de la pièce ${side} impossible: ${downloadError?.message || "fichier absent"}`);
      const ext = sourcePath.split(".").pop()?.toLowerCase() || "jpg";
      const destination = `profiles/${userId}/account-requests/${request_id}-${side}.${ext}`;
      const { error: uploadError } = await admin.storage.from("pieces-identite").upload(destination, file, {
        contentType: file.type || "image/jpeg", upsert: true, cacheControl: "3600",
      });
      if (uploadError) throw new Error(`Archivage sécurisé de la pièce ${side} impossible: ${uploadError.message}`);
      return destination;
    };
    let approvedIdentityFront: string | null = null;
    let approvedIdentityBack: string | null = null;
    try {
      approvedIdentityFront = await copyIdentityDocument(reqRow.piece_identite_recto_url ?? null, "recto");
      approvedIdentityBack = await copyIdentityDocument(reqRow.piece_identite_verso_url ?? null, "verso");
    } catch (copyError) {
      return json({ error: (copyError as Error).message, step, logs }, 400);
    }

    step = "upsert_profile";
    const profilePayload = {
      user_id: userId,
      email: reqRow.email,
      nom_complet: reqRow.nom_complet,
      nom: reqRow.nom || String(reqRow.nom_complet || "").trim().split(/\s+/)[0] || null,
      prenoms: reqRow.prenoms || String(reqRow.nom_complet || "").trim().split(/\s+/).slice(1).join(" ") || null,
      genre: reqRow.genre ?? null,
      telephone: reqRow.telephone,
      telephone_indicatif: reqRow.telephone_indicatif ?? null,
      telephone_local: reqRow.telephone_local ?? null,
      username: reqRow.username ?? String(reqRow.email).split("@")[0],
      poste: reqRow.poste_souhaite || finalRole,
      departement: reqRow.departement ?? null,
      photo_url: reqRow.photo_url ?? null,
      type_piece_identite: reqRow.type_piece_identite ?? null,
      numero_piece_identite: reqRow.numero_piece_identite ?? null,
      date_delivrance_piece_identite: reqRow.date_delivrance_piece ?? null,
      date_naissance: reqRow.date_naissance ?? null,
      lieu_naissance: reqRow.lieu_naissance ?? null,
      piece_identite_recto_url: approvedIdentityFront,
      piece_identite_verso_url: approvedIdentityBack,
      ocr_identity_data: reqRow.ocr_identity_data ?? {},
      recruteur_user_id: reqRow.recruteur_user_id ?? null,
      district_id: reqRow.district_id,
      region_id: reqRow.region_id,
      actif: false,
      type_compte: "interne",
      password_change_required: Boolean(tempPassword),
    };
    const { data: linkedProfile, error: linkedProfileError } = await admin
      .from("profiles").select("id,user_id,photo_url").eq("user_id", userId).maybeSingle();
    if (linkedProfileError) return json({ error: `Profil: ${linkedProfileError.message}`, step, logs }, 400);
    if (linkedProfile) {
      const { data: syncedProfileId, error: profileSyncError } = await admin.rpc("admin_sync_account_request_profile", {
        p_request_id: request_id,
        p_actor_user_id: callerUserId,
      });
      if (profileSyncError || !syncedProfileId) {
        return json({ error: `Synchronisation du profil: ${profileSyncError?.message ?? "profil non synchronisé"}`, step, logs }, 400);
      }
      log(`profil synchronisé depuis la demande: ${syncedProfileId}`);
    } else {
      const { error: profileInsertError } = await admin.from("profiles").insert({ id: userId, ...profilePayload });
      if (profileInsertError) return json({ error: `Profil: ${profileInsertError.message}`, step, logs }, 400);
    }
    const { error: identitySyncError } = await admin.from("profiles").update({
      type_piece_identite: reqRow.type_piece_identite ?? null,
      numero_piece_identite: reqRow.numero_piece_identite ?? null,
      date_delivrance_piece_identite: reqRow.date_delivrance_piece ?? null,
      date_naissance: reqRow.date_naissance ?? null,
      lieu_naissance: reqRow.lieu_naissance ?? null,
      piece_identite_recto_url: approvedIdentityFront,
      piece_identite_verso_url: approvedIdentityBack,
      ocr_identity_data: reqRow.ocr_identity_data ?? {},
      recruteur_user_id: reqRow.recruteur_user_id ?? null,
    }).eq("user_id", userId);
    if (identitySyncError) return json({ error: `Synchronisation des pièces d'identité: ${identitySyncError.message}`, step: "sync_identity", logs }, 400);

    step = "assign_role";
    const { error: roleErr } = await admin.rpc("admin_set_user_roles_with_primary_authorized", {
      p_user_id: userId,
      p_roles: [finalRole],
      p_primary_role: finalRole,
      p_actor_user_id: callerUserId,
    });
    if (roleErr) return json({ error: `Attribution du rôle impossible: ${roleErr.message}`, step, logs }, 400);

    step = "verify_role";
    const { data: rolesAfter, error: rolesAfterError } = await admin.from("user_roles").select("role,is_primary").eq("user_id", userId);
    if (rolesAfterError) return json({ error: `Vérification des rôles impossible: ${rolesAfterError.message}`, step, logs }, 400);
    const assigned = (rolesAfter ?? []).map((r: any) => r.role);
    const primaryAfter = (rolesAfter ?? []).find((r: any) => r.is_primary === true)?.role;
    if (!assigned.includes(finalRole) || primaryAfter !== finalRole) {
      return json({ error: `Rôle ou rôle principal non persisté. Rôle demandé: ${finalRole}; principal actuel: ${primaryAfter ?? "aucun"}`, step, logs }, 500);
    }
    log(`rôles après attribution: ${assigned.join(", ")}`);

    step = "assign_geographic_scope";
    const coverage = String(roleRecord.niveau_couverture || "global");
    const zoneParams: Record<string, string | null> = {
      p_district_id: reqRow.district_id ?? null,
      p_region_id: reqRow.region_id ?? null,
      p_departement_geo_id: reqRow.departement_geo_id ?? null,
      p_sous_prefecture_id: reqRow.sous_prefecture_id ?? null,
    };
    const requiredZoneParam: Record<string, string> = {
      district: "p_district_id",
      region: "p_region_id",
      departement: "p_departement_geo_id",
      sous_prefecture: "p_sous_prefecture_id",
    };
    if (coverage !== "global" && !requiredZoneParam[coverage]) {
      return json({ error: `Niveau de couverture non pris en charge pour le rôle: ${coverage}`, step, logs }, 400);
    }
    if (coverage !== "global" && !zoneParams[requiredZoneParam[coverage]]) {
      const { data: existingZone, error: existingZoneError } = await admin
        .from("zone_assignments")
        .select("zone_type,zone_id")
        .eq("user_id", userId)
        .eq("zone_type", coverage)
        .limit(1)
        .maybeSingle();
      if (existingZoneError) return json({ error: `Lecture de la zone existante impossible: ${existingZoneError.message}`, step, logs }, 400);
      if (existingZone?.zone_type === coverage && existingZone.zone_id) {
        zoneParams[requiredZoneParam[coverage]] = existingZone.zone_id;
        log(`zone existante conservée pour le rôle: ${coverage}`);
      }
    }
    const { error: zoneError } = await admin.rpc("admin_assign_requested_user_zone", {
      p_user_id: userId,
      p_role_code: finalRole,
      ...zoneParams,
      p_actor_user_id: callerUserId,
    });
    if (zoneError) return json({ error: `Attribution de la zone géographique impossible: ${zoneError.message}`, step, logs }, 400);

    if (coverage !== "global") {
      const { data: assignedZone, error: assignedZoneError } = await admin
        .from("zone_assignments")
        .select("zone_type,zone_id")
        .eq("user_id", userId)
        .maybeSingle();
      const expectedZoneId = zoneParams[requiredZoneParam[coverage]];
      if (assignedZoneError || !assignedZone || assignedZone.zone_type !== coverage || assignedZone.zone_id !== expectedZoneId) {
        return json({ error: "La zone choisie n'a pas été enregistrée correctement.", step, logs }, 500);
      }
    }
    log(`couverture géographique confirmée: ${coverage}`);

    step = "activate_profile";
    const { data: activationRows, error: activationError } = await admin.rpc("admin_set_profile_active_authorized", {
      p_user_id: userId,
      p_actif: true,
      p_actor_user_id: callerUserId,
    });
    if (activationError) return json({ error: `Activation du profil: ${activationError.message}`, step, logs }, 400);
    const activeProfile = (activationRows ?? []).find((p: any) => p.user_id === userId || p.profile_id === userId);
    if (!activeProfile || activeProfile.actif !== true) {
      return json({ error: "Le compte n'a pas été activé de façon persistante.", step, logs }, 500);
    }

    step = "update_request";
    const { data: updatedRequest, error: updErr } = await admin.from("account_requests").update({
      statut: "approuve",
      auth_user_id: userId,
      role_souhaite: finalRole,
      traite_par: callerUserId,
      traite_le: new Date().toISOString(),
    }).eq("id", request_id).select("id,statut,auth_user_id").maybeSingle();
    if (updErr) return json({ error: updErr.message, step, logs }, 400);
    if (!updatedRequest || updatedRequest.statut !== "approuve" || updatedRequest.auth_user_id !== userId) {
      return json({ error: "La demande n'a pas été enregistrée comme approuvée.", step, logs }, 500);
    }
    if (reqRow.contract_required === true) {
      step = "finalize_approved_account_contract";
      const secretResult = await admin.rpc("notification_get_internal_secret");
      if (secretResult.error || typeof secretResult.data !== "string" || !secretResult.data) {
        return json({ error: "Secret interne indisponible pour finaliser le contrat. La connexion reste verrouillée jusqu'à reprise.", step, logs }, 500);
      }
      const finalizeResponse = await fetch(`${Deno.env.get("SUPABASE_URL")}/functions/v1/contract-workflow`, {
        method: "POST",
        headers: { Authorization: `Bearer ${serviceRoleKey}`, apikey: serviceRoleKey, "Content-Type": "application/json", "x-agricapital-account-secret": secretResult.data },
        body: JSON.stringify({ action: "finalize_account_request", request_id, actor_user_id: callerUserId }),
      });
      const finalizeResult = await finalizeResponse.json().catch(() => ({}));
      if (!finalizeResponse.ok || finalizeResult?.success !== true) {
        return json({ error: String(finalizeResult?.error || "Le contrat n'a pas pu être finalisé. La connexion reste verrouillée jusqu'à reprise."), step, contract: finalizeResult, logs }, 500);
      }
      log("contrat finalisé et lié au compte utilisateur: " + String(finalizeResult.reference || ""));
    }
    const { data: finalProfile } = await admin.from("profiles").select("actif").eq("user_id", userId).maybeSingle();
    if (finalProfile?.actif !== true) {
      return json({ error: "La demande a été traitée mais le profil reste inactif. L'activation n'a pas été confirmée.", step: "verify_activation", logs }, 500);
    }
    step = "unlock_approved_auth_user";
    const { data: unlockedUser, error: unlockError } = await admin.auth.admin.updateUserById(userId, { ban_duration: "none" });
    if (unlockError || (unlockedUser?.user as any)?.banned_until) {
      return json({ error: `La demande est approuvée, mais la réouverture de la connexion doit être vérifiée : ${unlockError?.message ?? "blocage Auth toujours présent"}`, step, logs }, 500);
    }
    log(`connexion Auth rétablie après approbation explicite: ${userId}`);
    step = "welcome_notification";
    const welcomeDedupeKey = `account-welcome:${userId}`;
    let welcomeNotificationCreated = false;
    const { data: existingWelcome, error: welcomeLookupError } = await admin
      .from("notifications").select("id").eq("dedupe_key", welcomeDedupeKey).maybeSingle();
    if (welcomeLookupError) {
      log(`notification de bienvenue non vérifiée: ${welcomeLookupError.message}`);
    } else if (existingWelcome) {
      welcomeNotificationCreated = true;
    } else {
      const { error: welcomeError } = await admin.from("notifications").insert({
        user_id: userId,
        type: "account_welcome",
        title: "Bienvenue chez AgriCapital",
        message: `Bienvenue ${formatPersonName(reqRow.nom, reqRow.prenoms, reqRow.nom_complet)} ! Votre compte AgriCapital est activé. Vous pouvez dès maintenant accéder à votre espace et utiliser les fonctionnalités correspondant à votre rôle.`,
        data: { route: "/dashboard", role: finalRole, account_request_id: request_id },
        read: false,
        dedupe_key: welcomeDedupeKey,
      });
      if (welcomeError) log(`notification de bienvenue non créée: ${welcomeError.message}`);
      else welcomeNotificationCreated = true;
    }

    step = "welcome_dispatch";
    let welcomeDelivery: Record<string, unknown> | null = null;
    try {
      const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
      const notifyResponse = await fetch(`${Deno.env.get("SUPABASE_URL")}/functions/v1/send-account-approved-notification`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${serviceKey}`,
          apikey: serviceKey,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          request_id,
          used_own_password: !tempPassword,
          temp_password: tempPassword ?? undefined,
        }),
      });
      welcomeDelivery = await notifyResponse.json().catch(() => ({ success: false, error: "Réponse de notification illisible" }));
      if (!notifyResponse.ok || welcomeDelivery?.success !== true) {
        log(`bienvenue non confirmée: ${String(welcomeDelivery?.error ?? notifyResponse.status)}`);
      } else {
        log(`bienvenue distribuée: SMS=${String(welcomeDelivery?.sms_sent)} email=${String(welcomeDelivery?.email_sent)}`);
      }
    } catch (dispatchError) {
      log(`échec de distribution bienvenue: ${(dispatchError as Error).message}`);
    }

    return json({
      success: true,
      user_id: userId,
      role: finalRole,
      roles: assigned,
      actif: finalProfile.actif,
      request_status: updatedRequest.statut,
      temp_password: tempPassword,
      welcome_notification_created: welcomeNotificationCreated,
      welcome_delivery: welcomeDelivery,
      logs,
    });
  } catch (e) {
    console.error("approve-account-request error", step, e);
    return json({ error: (e as Error).message, step, logs }, 500);
  }
});
