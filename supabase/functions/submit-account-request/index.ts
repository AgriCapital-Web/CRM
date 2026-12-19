import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (p: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(p), { headers: { ...corsHeaders, "Content-Type": "application/json" }, status });

// Le catalogue public des rôles en base est la seule source de vérité pour les demandes de compte.

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });

  let step = "init";
  try {
    const admin = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
      { auth: { autoRefreshToken: false, persistSession: false } },
    );

    const body = await req.json();
    const {
      username, email, nom_complet, nom, prenoms, genre, telephone, telephone_indicatif, telephone_local, role_souhaite,
      poste_souhaite, district_id: requestedDistrictId, region_id: requestedRegionId,
      departement_geo_id: requestedDepartementGeoId, sous_prefecture_id: requestedSousPrefectureId,
      departement, justification, photo_url, type_piece_identite, numero_piece_identite, date_delivrance_piece, date_naissance, lieu_naissance, piece_identite_recto_url, piece_identite_verso_url, ocr_identity_data, recruteur_user_id,
    } = body ?? {};
    step = "validate_body";
    const cleanNomComplet = String(nom_complet || [nom, prenoms].filter(Boolean).join(" ")).trim();
    const nameParts = cleanNomComplet.split(/\s+/).filter(Boolean);
    const cleanNom = String(nom || nameParts[0] || "").trim();
    const cleanPrenoms = String(prenoms || nameParts.slice(1).join(" ")).trim();
    let district_id = requestedDistrictId ?? null;
    let region_id = requestedRegionId ?? null;
    let departement_geo_id = requestedDepartementGeoId ?? null;
    let sous_prefecture_id = requestedSousPrefectureId ?? null;

    if (!username || !email || !cleanNomComplet || !telephone || !role_souhaite || !["M", "F"].includes(String(genre))) {
      return json({ error: "Champs obligatoires manquants (identifiant, e-mail, nom, téléphone, genre et rôle).", step: "validate_body" }, 400);
    }
    if (!String(username).trim()) {
      return json({ error: "Veuillez saisir un nom d'utilisateur.", step: "validate_username" }, 400);
    }

    if (!photo_url || !piece_identite_recto_url || !piece_identite_verso_url || !type_piece_identite || !recruteur_user_id) {
      return json({ error: "Photo de profil, type de pièce, recto, verso et recruteur sont obligatoires.", step: "validate_identity" }, 400);
    }
    const identityType = String(type_piece_identite).trim().toLowerCase();
    if (!["cni", "passeport", "attestation", "carte_consulaire", "autre"].includes(identityType)) {
      return json({ error: "Type de pièce d'identité non reconnu.", step: "validate_identity" }, 400);
    }
    const expectedPaths = [
      { path: String(photo_url), prefix: "pending/profile/" },
      { path: String(piece_identite_recto_url), prefix: "pending/identity_front/" },
      { path: String(piece_identite_verso_url), prefix: "pending/identity_back/" },
    ];
    for (const item of expectedPaths) {
      if (!item.path.startsWith(item.prefix)) return json({ error: "Une pièce jointe ne provient pas du circuit de dépôt autorisé.", step: "validate_identity" }, 400);
      const segments = item.path.split("/");
      const { data: objects, error: objectError } = await admin.storage.from("account-request-photos").list(segments.slice(0, 2).join("/"), { search: segments[2], limit: 1 });
      if (objectError || !(objects || []).some((object: any) => object.name === segments[2])) return json({ error: "Une pièce jointe est introuvable. Veuillez la déposer à nouveau.", step: "validate_identity" }, 400);
    }
    step = "validate_role";
    const roleCode = String(role_souhaite) === "responsable_zone" ? "responsable_district" : String(role_souhaite);
    const { data: publicRole, error: publicRoleError } = await admin
      .from("v_public_signup_roles")
      .select("code,nom,niveau_couverture,actif")
      .eq("code", roleCode)
      .eq("actif", true)
      .maybeSingle();
    if (publicRoleError) return json({ error: "Impossible de vérifier le poste choisi dans le catalogue.", step: "validate_role" }, 500);
    if (!publicRole) return json({ error: `Le poste choisi n'est pas disponible pour une demande de compte: ${roleCode}`, step: "validate_role" }, 400);

    // Le niveau de couverture vient du catalogue en base : aucun mapping de rôle
    // divergent n'est maintenu dans cette fonction.
    step = "validate_geo";
    const scope = String(publicRole.niveau_couverture || "global");
    const validScopes = ["global", "district", "region", "departement", "sous_prefecture"];
    if (!validScopes.includes(scope)) return json({ error: "Le niveau de couverture du poste est invalide.", step: "validate_geo" }, 400);
    district_id = null; region_id = null; departement_geo_id = null; sous_prefecture_id = null;
    if (scope !== "global") {
      const targetId = scope === "district" ? body?.district_id
        : scope === "region" ? body?.region_id
        : scope === "departement" ? body?.departement_geo_id
        : body?.sous_prefecture_id;
      if (!targetId) return json({ error: "La zone géographique exigée par le rôle est obligatoire.", step: "validate_geo" }, 400);

      const tableByScope: Record<string, string> = {
        district: "v_geo_districts", region: "v_geo_regions",
        departement: "v_geo_departements", sous_prefecture: "v_geo_sous_prefectures",
      };
      const { data: target, error: targetError } = await (admin as any).from(tableByScope[scope]).select("*").eq("id", targetId).maybeSingle();
      if (targetError || !target) return json({ error: "La zone sélectionnée n'existe pas ou n'est pas active.", step: "validate_geo" }, 400);

      if (scope === "district") {
        district_id = target.id;
      } else if (scope === "region") {
        region_id = target.id; district_id = target.district_id || null;
      } else if (scope === "departement") {
        departement_geo_id = target.id; region_id = target.region_id || null;
        if (region_id) {
          const { data: parentRegion } = await (admin as any).from("v_geo_regions").select("district_id").eq("id", region_id).maybeSingle();
          district_id = parentRegion?.district_id || null;
        }
      } else {
        sous_prefecture_id = target.id; departement_geo_id = target.departement_id || null;
        if (departement_geo_id) {
          const { data: parentDepartment } = await (admin as any).from("v_geo_departements").select("region_id").eq("id", departement_geo_id).maybeSingle();
          region_id = parentDepartment?.region_id || null;
        }
        if (region_id) {
          const { data: parentRegion } = await admin.from("v_geo_regions").select("district_id").eq("id", region_id).maybeSingle();
          district_id = parentRegion?.district_id || null;
        }
      }
    }

    step = "validate_recruiter";
    const { data: eligibleRecruiters, error: recruiterError } = await admin.rpc("list_public_recruiters", {
      p_district_id: district_id,
      p_region_id: region_id,
      p_departement_id: departement_geo_id,
      p_sous_prefecture_id: sous_prefecture_id,
    });
    if (recruiterError) return json({ error: "Impossible de vérifier le recruteur sélectionné.", step }, 500);
    if (!(eligibleRecruiters || []).some((item: any) => item.user_id === recruteur_user_id)) {
      return json({ error: "Le recruteur choisi n'est pas actif ou ne couvre pas la zone géographique de cette demande.", step }, 400);
    }

    step = "check_existing_account";
    const cleanUsername = String(username).trim();
    const cleanEmail = String(email).trim().toLowerCase();

    // Username déjà pris ?
    const { data: available } = await admin.rpc("username_available", { _username: cleanUsername });
    if (available === false) {
      return json({ error: "Cet identifiant est déjà utilisé. Choisissez-en un autre.", step: "username_available" }, 409);
    }

    // Email déjà existant ? (aucune donnée personnelle renvoyée au client)
    const { data: existingProfile } = await admin
      .from("profiles")
      .select("id,user_id")
      .ilike("email", cleanEmail)
      .maybeSingle();

    // Réponse identique que l'email existe ou non (anti-énumération de comptes).
    const genericAccepted = () => json({ success: true, immediate_access: false });

    if (existingProfile?.user_id) {
      console.log("submit-account-request: email déjà rattaché à un compte (réponse générique)");
      return genericAccepted();
    }

    const [{ data: duplicateEmailRequest, error: duplicateEmailError }, { data: duplicateUsernameRequest, error: duplicateUsernameError }] = await Promise.all([
      admin.from("account_requests").select("id").ilike("email", cleanEmail).eq("statut", "en_attente").limit(1).maybeSingle(),
      admin.from("account_requests").select("id").ilike("username", cleanUsername).eq("statut", "en_attente").limit(1).maybeSingle(),
    ]);
    if (duplicateEmailError || duplicateUsernameError) {
      return json({ error: "Impossible de vérifier les demandes déjà enregistrées.", step: "check_existing_request" }, 500);
    }
    if (duplicateEmailRequest || duplicateUsernameRequest) return genericAccepted();

    // Une demande ne crée ni utilisateur Auth, ni profil, ni rôle, ni mot de passe.
    step = "save_request";
    const { data: savedRequest, error: reqErr } = await admin.from("account_requests").insert({
      nom_complet: cleanNomComplet,
      nom: cleanNom,
      prenoms: cleanPrenoms,
      genre,
      email: cleanEmail,
      telephone: String(telephone ?? "").trim(),
      telephone_indicatif: telephone_indicatif ?? null,
      telephone_local: telephone_local ?? null,
      username: cleanUsername,
      poste_souhaite: poste_souhaite ?? role_souhaite,
      role_souhaite,
      district_id: district_id ?? null,
      region_id: region_id ?? null,
      departement_geo_id: departement_geo_id ?? null,
      sous_prefecture_id: sous_prefecture_id ?? null,
      departement: departement ?? null,
      justification: justification ?? null,
      photo_url: photo_url ?? null,
      type_piece_identite: identityType,
      numero_piece_identite: numero_piece_identite ?? null,
      date_delivrance_piece: date_delivrance_piece || null,
      date_naissance: date_naissance || null,
      lieu_naissance: lieu_naissance ?? null,
      piece_identite_recto_url: piece_identite_recto_url,
      piece_identite_verso_url: piece_identite_verso_url,
      ocr_identity_data: ocr_identity_data && typeof ocr_identity_data === "object" ? ocr_identity_data : {},
      recruteur_user_id,
      statut: "en_attente",
    }).select("id").single();

    if (reqErr || !savedRequest) {
      console.error("insert account_requests failed", reqErr);
      return json({ error: "Votre demande n'a pas pu être enregistrée. Veuillez réessayer." }, 400);
    }

    // Notification interne aux administrateurs (appel serveur-à-serveur authentifié)
    try {
      await fetch(`${Deno.env.get("SUPABASE_URL")}/functions/v1/send-account-request-notification`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")}`,
        },
        body: JSON.stringify({
          requestData: {
            nom_complet: cleanNomComplet, nom: cleanNom, prenoms: cleanPrenoms, email: cleanEmail, telephone,
            username: cleanUsername, poste: poste_souhaite ?? role_souhaite,
            role_souhaite, region_id: region_id ?? null, district_id: district_id ?? null,
            departement_geo_id: departement_geo_id ?? null, sous_prefecture_id: sous_prefecture_id ?? null,
          },
        }),
      });
    } catch (notifErr) {
      console.warn("notification admin non envoyée", notifErr);
    }

    return json({
      success: true,
      request_id: savedRequest.id,
      username: cleanUsername,
      immediate_access: false,
    });
  } catch (e) {
    console.error("submit-account-request error", e);
    return json({ error: (e as Error).message, step }, 500);
  }
});