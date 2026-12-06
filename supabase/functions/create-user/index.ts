import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

const ALLOWED_ORIGINS = new Set((Deno.env.get("ALLOWED_ORIGINS") || "https://agricapital.ci,https://www.agricapital.ci,https://app.agricapital.ci,https://portail.agricapital.ci,http://localhost:5173,http://localhost:8080").split(",").map((v) => v.trim()).filter(Boolean));
const corsHeaders = (req: Request) => {
  const origin = req.headers.get("origin") || "";
  const headers: Record<string,string> = {
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST,OPTIONS",
    "Vary": "Origin",
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
  };
  if (origin && ALLOWED_ORIGINS.has(origin)) headers["Access-Control-Allow-Origin"] = origin;
  return headers;
};

const VALID_ROLES = [
  "super_admin","responsable_operations","responsable_commercial","comptable","commercial",
  "service_client","assistant_administratif","chef_equipe_commercial","chef_equipe_technique",
  "chef_equipe_service_client","associe_actionnaire","dg",
];

const jsonResponse = (payload: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(payload), {
    headers: { ...corsHeaders, "Content-Type": "application/json" },
    status,
  });

const findAuthUserByEmail = async (supabase: any, email: string) => {
  const perPage = 1000;

  for (let page = 1; page <= 20; page += 1) {
    const { data, error } = await supabase.auth.admin.listUsers({ page, perPage });
    if (error) throw error;

    const match = data?.users?.find(
      (user: any) => user.email?.toLowerCase() === email.toLowerCase(),
    );

    if (match || !data?.users || data.users.length < perPage) {
      return match || null;
    }
  }

  return null;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders(req) });
  }

  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
      {
        auth: {
          autoRefreshToken: false,
          persistSession: false,
        },
      }
    );

    // --- Authentification et autorisation du caller (admin uniquement) ---
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "").trim();
    if (!token) return jsonResponse({ success: false, error: "Non authentifié" }, 401);
    const { data: callerData } = await supabase.auth.getUser(token);
    const caller = callerData?.user;
    if (!caller) return jsonResponse({ success: false, error: "Session invalide" }, 401);
    const { data: isAdmin } = await supabase.rpc("is_admin", { _user_id: caller.id });
    if (!isAdmin) {
      return jsonResponse({ success: false, error: "Accès réservé aux administrateurs" }, 403);
    }



    const { 
      email: rawEmail, 
      password, 
      nom_complet,
      telephone,
      telephone_indicatif,
      telephone_local,
      equipe_id,
      photo_url,
      role,
      username,
      whatsapp,
      whatsapp_indicatif,
      whatsapp_local,
      departement,
      relation_rh,
      taux_commission,
      district_id,
      region_id,
      poste
    } = await req.json();
    const email = String(rawEmail || "").trim().toLowerCase();
    const requestedRole = String(role || "").trim();
    const invalidRole = !VALID_ROLES.includes(requestedRole);

    // Input validation
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 255) {
      return jsonResponse({ success: false, error: "Email invalide" }, 400);
    }

    if (!password || password.length < 12 || password.length > 128) {
      return jsonResponse({ 
        success: false, 
        error: "Mot de passe invalide. Doit contenir entre 12 et 128 caractères." 
      }, 400);
    }

    if (!nom_complet || nom_complet.length < 2 || nom_complet.length > 100) {
      return jsonResponse({ 
        success: false, 
        error: "Nom complet invalide. Doit contenir entre 2 et 100 caractères." 
      }, 400);
    }

    if (!requestedRole) {
      return jsonResponse({
        success: false,
        error: "Attribuez exactement un rôle à ce compte.",
      }, 400);
    }

    if (invalidRole) {
      return jsonResponse({ success: false, error: `Rôle inconnu ou inactif : ${requestedRole}` }, 400);
    }
    const { data: roleAllowed, error: rolePermissionError } = await supabase.rpc("user_can_assign_app_role", {
      p_actor_user_id: caller.id,
      p_role_code: requestedRole,
    });
    if (rolePermissionError || roleAllowed !== true) {
      return jsonResponse({ success: false, error: "Vous ne pouvez pas attribuer ce rôle." }, 403);
    }

    console.log("User creation initiated");

    // Never overwrite an existing account's password from the creation flow.
    const { data: existingProfiles, error: existingProfileError } = await supabase
      .from("profiles")
      .select("id,user_id,email")
      .ilike("email", email)
      .limit(1);

    if (existingProfileError) {
      console.error("Existing profile lookup error:", existingProfileError);
      throw new Error("Impossible de vérifier l'existence du profil utilisateur");
    }

    const existingProfile = existingProfiles?.[0] || null;

    if (existingProfile?.user_id) {
      return jsonResponse({
        success: false,
        error: "Un compte existe déjà avec cet email. Utilisez la gestion des utilisateurs ou la réinitialisation du mot de passe.",
      }, 409);
    }

    const { data: authData, error: authError } = await supabase.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { nom_complet, username },
      app_metadata: { crm_provisioned: true, existing_profile_id: existingProfile?.user_id ? undefined : existingProfile?.id },
    });

    if (authError) {
      const duplicateAuthUser = /already|registered|exists|duplicate/i.test(authError.message || "")
        ? await findAuthUserByEmail(supabase, email)
        : null;

      if (duplicateAuthUser) {
        return jsonResponse({
          success: false,
          error: "Un compte de connexion existe déjà avec cet email. Réinitialisez son mot de passe au lieu de le recréer.",
        }, 409);
      }

      console.error("Auth error:", authError);
      throw authError;
    }

    const authUser = authData.user;
    console.log("User authentication record created:", authUser.id);

    if (!authUser?.id) {
      throw new Error("Compte Auth introuvable après création ou mise à jour");
    }

    // Upsert profile (handle_new_user trigger may have already created a base row)
    const profilePayload = {
        user_id: authUser.id,
        email,
        nom_complet,
        telephone: telephone || null,
        telephone_indicatif: telephone_indicatif || null,
        telephone_local: telephone_local || null,
        whatsapp: whatsapp || null,
        whatsapp_indicatif: whatsapp_indicatif || null,
        whatsapp_local: whatsapp_local || null,
        departement: departement || null,
        relation_rh: relation_rh || 'Employé',
        taux_commission: taux_commission ? Number(taux_commission) : null,
        district_id: district_id || null,
        region_id: region_id || null,
        poste: poste || null,
        equipe_id: equipe_id || null,
        photo_url: photo_url || null,
        username: username || email.split('@')[0],
        actif: true,
    };

    const profileQuery = existingProfile
      ? supabase.from("profiles").update(profilePayload).eq("id", existingProfile.id)
      : supabase.from("profiles").update(profilePayload).eq("id", authUser.id);

    const { error: profileError } = await profileQuery;

    if (profileError) {
      console.error("Profile error:", profileError);
      await supabase.auth.admin.deleteUser(authUser.id);
      throw profileError;
    }

    console.log("Profile created successfully");

    // Un seul rôle est conservé par compte.
    const { error: deleteRolesError } = await supabase
      .from("user_roles")
      .delete()
      .eq("user_id", authUser.id);
    if (deleteRolesError) throw new Error("Impossible de préparer l'attribution du rôle unique.");

    const { error: roleError } = await supabase
      .from("user_roles")
      .insert({ user_id: authUser.id, role: requestedRole });
    if (roleError) throw new Error("Impossible d'attribuer le rôle unique : " + roleError.message);

    const { data: persistedRoles, error: verifyRolesError } = await supabase
      .from("user_roles")
      .select("role")
      .eq("user_id", authUser.id);
    if (verifyRolesError) throw new Error(`Impossible de vérifier le rôle : ${verifyRolesError.message}`);
    if ((persistedRoles || []).length !== 1 || persistedRoles[0].role !== requestedRole) {
      throw new Error("Le rôle unique n'a pas été enregistré correctement.");
    }

    console.log("User roles assigned successfully");

    return jsonResponse({
      success: true,
      message: "Utilisateur créé avec succès",
      user_id: authUser.id,
      email,
      user_already_existed: false,
    });
  } catch (error: any) {
    console.error("Error:", error);
    return jsonResponse({ 
      success: false, 
      error: error?.message || "Une erreur est survenue lors de la création de l'utilisateur" 
    }, 400);
  }
});
