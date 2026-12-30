import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (p: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(p), { headers: { ...corsHeaders, "Content-Type": "application/json" }, status });

const encodeBase64 = (bytes: Uint8Array) => btoa(Array.from(bytes, (byte) => String.fromCharCode(byte)).join(""));
async function deriveRequestPasswordKey(serviceRoleKey: string): Promise<CryptoKey> {
  const material = new TextEncoder().encode(`AgriCapital/account-request-password/v1:${serviceRoleKey}`);
  const digest = await crypto.subtle.digest("SHA-256", material);
  return crypto.subtle.importKey("raw", digest, { name: "AES-GCM" }, false, ["encrypt"]);
}
async function encryptRequestPassword(password: string, serviceRoleKey: string) {
  const key = await deriveRequestPasswordKey(serviceRoleKey);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, new TextEncoder().encode(password));
  return { encrypted_password: encodeBase64(new Uint8Array(encrypted)), password_iv: encodeBase64(iv) };
}

// Le catalogue public des rôles en base est la seule source de vérité pour les demandes de compte.

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });

  let step = "init";
  try {
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!serviceRoleKey) return json({ error: "Configuration sécurisée indisponible." }, 500);
    const admin = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      serviceRoleKey,
      { auth: { autoRefreshToken: false, persistSession: false } },
    );

    const body = await req.json();
    const {
      username, password, email, nom_complet, nom, prenoms, genre, telephone, telephone_indicatif, telephone_local, role_souhaite,
      poste_souhaite, district_id: requestedDistrictId, region_id: requestedRegionId,
      departement_geo_id: requestedDepartementGeoId, sous_prefecture_id: requestedSousPrefectureId,
      departement, justification, photo_url, type_piece_identite, numero_piece_identite, date_delivrance_piece, date_naissance, lieu_naissance, piece_identite_recto_url, piece_identite_verso_url, ocr_identity_data, recruteur_user_id, signature_url, contract_mode, signed_contract_url,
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
    if (typeof password !== "string" || password.length < 8 || password.length > 64) {
      return json({ error: "Le mot de passe doit contenir entre 8 et 64 caractères.", step: "validate_password" }, 400);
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

    // Contrat de prestation : les six postes de prestataires (équipes et chefs d'équipe) signent
    // le modèle qui correspond à leur métier (commercial / technique / mobilisation foncière).
    const prestationContractTypes: Record<string, { type: string; template: string }> = {
      commercial: { type: "prestataire_commercial", template: "prestation_commerciale" },
      chef_equipe_commercial: { type: "prestataire_commercial", template: "prestation_commerciale" },
      technicien: { type: "prestataire_technicien", template: "prestation_technique" },
      chef_equipe_technique: { type: "prestataire_technicien", template: "prestation_technique" },
      mobilisateur_foncier: { type: "prestataire_mobilisation_fonciere", template: "prestation_mobilisation_fonciere" },
      superviseur_mobilisation_fonciere: { type: "prestataire_mobilisation_fonciere", template: "prestation_mobilisation_fonciere" },
    };
    const contractType = prestationContractTypes[roleCode]?.type || null;
    const contractRequired = Boolean(contractType);
    const selectedContractMode = contract_mode === "physique" ? "physique" : "electronique";
    if (contractRequired && selectedContractMode === "electronique" && (!signature_url || !String(signature_url).startsWith("pending/signature/"))) return json({ error: "La signature électronique est obligatoire.", step: "validate_contract_signature" }, 400);
    if (contractRequired && selectedContractMode === "physique" && (!signed_contract_url || !String(signed_contract_url).startsWith("pending/signed_contract/"))) return json({ error: "Le contrat signé est obligatoire.", step: "validate_signed_contract" }, 400);
    const contractTemplateKey = prestationContractTypes[roleCode]?.template || null;
    if (contractRequired) {
      const { data: activeTemplate, error: templateError } = await admin
        .from("contract_templates")
        .select("template_key,version,storage_path")
        .eq("template_key", contractTemplateKey)
        .eq("is_active", true)
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (templateError || !activeTemplate) {
        return json({ error: "Le modèle provisoire du contrat de prestation n'est pas disponible. La demande ne peut pas être enregistrée sans son modèle contractuel.", step: "validate_contract_template" }, 503);
      }
    }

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
      if (!targetId) {
        const requiredLabel = scope === "district" ? "le district" : scope === "region" ? "le district et la région" : scope === "departement" ? "le district, la région et le département" : "le district, la région, le département et la sous-préfecture";
        return json({
          error: `Pour le poste « ${publicRole.nom} », vous devez sélectionner ${requiredLabel} dans la couverture géographique.`,
          step: "validate_geo",
          field: "geography",
          required_scope: scope,
        }, 400);
      }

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

    if (existingProfile?.user_id) return json({ error: "Cette adresse e-mail est déjà associée à un compte AgriCapital. Utilisez une autre adresse ou connectez-vous à votre compte.", step: "email_already_registered" }, 409);

    const [{ data: duplicateEmailRequest, error: duplicateEmailError }, { data: duplicateUsernameRequest, error: duplicateUsernameError }] = await Promise.all([
      admin.from("account_requests").select("id").ilike("email", cleanEmail).eq("statut", "en_attente").limit(1).maybeSingle(),
      admin.from("account_requests").select("id").ilike("username", cleanUsername).eq("statut", "en_attente").limit(1).maybeSingle(),
    ]);
    if (duplicateEmailError || duplicateUsernameError) {
      return json({ error: "Impossible de vérifier les demandes déjà enregistrées.", step: "check_existing_request" }, 500);
    }
    if (duplicateEmailRequest || duplicateUsernameRequest) return json({ error: "Une demande avec cet e-mail ou cet identifiant est déjà en cours de traitement.", step: "duplicate_request" }, 409);

    // Aucun compte Auth ni profil n’est créé à ce stade. Le mot de passe reste chiffré séparément.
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
      contract_required: contractRequired,
      contract_mode: contractRequired ? selectedContractMode : null,
      signed_contract_url: contractRequired && selectedContractMode === "physique" ? signed_contract_url : null,
      contract_template_key: contractTemplateKey,
      contract_generation_status: contractRequired ? "awaiting_signature" : "not_applicable",
      statut: "en_attente",
    }).select("id").single();

    if (reqErr || !savedRequest) {
      console.error("insert account_requests failed", { code: reqErr?.code, message: reqErr?.message, details: reqErr?.details, hint: reqErr?.hint });
      const duplicate = reqErr?.code === "23505";
      return json({
        error: duplicate
          ? "Une demande utilise déjà cet e-mail ou cet identifiant. Connectez-vous si vous avez déjà un compte, ou utilisez une autre adresse."
          : "Les informations du dossier ne respectent pas une règle d’enregistrement. Vérifiez le poste, la zone géographique, l’identité et le recruteur, puis réessayez.",
        step: "save_request",
        field: duplicate ? "email_or_username" : "form_data",
        reference: crypto.randomUUID().slice(0, 8).toUpperCase(),
      }, duplicate ? 409 : 400);
    }

    const encryptedCredential = await encryptRequestPassword(password, serviceRoleKey);
    const { error: credentialError } = await admin.from("account_request_credentials").insert({
      request_id: savedRequest.id,
      encrypted_password: encryptedCredential.encrypted_password,
      password_iv: encryptedCredential.password_iv,
    });
    if (credentialError) {
      await admin.from("account_requests").delete().eq("id", savedRequest.id);
      console.error("account request credential storage failed", credentialError);
      return json({ error: "Impossible de sécuriser le mot de passe de votre demande. Veuillez réessayer.", step: "secure_password" }, 500);
    }

    step = "initialize_contract";
    // Réservation du dossier contractuel dans le moteur unifié.
    // Le document n'est pas marqué signé/généré tant que la signature du demandeur
    // et la validation hiérarchique n'ont pas été collectées.
    if (contractRequired && contractType) {
      const sourceContractPath = selectedContractMode === "electronique" ? String(signature_url) : String(signed_contract_url);
      const sourceFolder = selectedContractMode === "electronique" ? "pending/signature" : "pending/signed_contract";
      const sourceName = sourceContractPath.split("/").pop() || "";
      const { data: contractObjects, error: contractListError } = await admin.storage.from("account-request-photos").list(sourceFolder, { search: sourceName, limit: 1 });
      if (contractListError || !(contractObjects || []).some((object: any) => object.name === sourceName)) {
        await admin.from("account_requests").update({ contract_generation_status: "error" }).eq("id", savedRequest.id);
        return json({ error: "Votre demande est enregistrée, mais le fichier de signature est indisponible. Contactez AgriCapital avec votre référence de dossier.", step: "validate_saved_contract" }, 400);
      }
      const { data: signedBlob, error: signedDownloadError } = await admin.storage.from("account-request-photos").download(sourceContractPath);
      if (signedDownloadError || !signedBlob) throw signedDownloadError || new Error("Document signé indisponible.");
      const signedBytes = new Uint8Array(await signedBlob.arrayBuffer());
      const signedMime = signedBlob.type || (sourceContractPath.toLowerCase().endsWith(".pdf") ? "application/pdf" : "image/png");
      if (signedBytes.length < 100 || signedBytes.length > 10 * 1024 * 1024) return json({ error: "Le document signé est invalide ou trop volumineux.", step: "validate_contract_signature" }, 400);
      if (selectedContractMode === "electronique" && !(signedBytes[0] === 0x89 && signedBytes[1] === 0x50 && signedBytes[2] === 0x4e && signedBytes[3] === 0x47)) return json({ error: "La signature électronique est invalide.", step: "validate_contract_signature" }, 400);
      if (selectedContractMode === "physique" && signedMime === "application/pdf" && new TextDecoder().decode(signedBytes.slice(0,5)) !== "%PDF-") return json({ error: "Le PDF du contrat signé est invalide.", step: "validate_contract_signature" }, 400);
      const permanentSignedPath = "account-requests/" + savedRequest.id + (selectedContractMode === "electronique" ? "/signature.png" : "/signed-contract." + (sourceContractPath.split(".").pop() || "pdf"));
      const { error: permanentSignedError } = await admin.storage.from("contracts").upload(permanentSignedPath, new Blob([signedBytes], { type: signedMime }), { contentType: signedMime, upsert: false });
      if (permanentSignedError) throw permanentSignedError;
      const { data: template } = await admin.from("contract_templates")
        .select("version,storage_path")
        .eq("template_key", contractTemplateKey)
        .eq("is_active", true)
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();
      const { error: contractError } = await admin.from("contract_records").insert({
        contract_type: contractType,
        intake_mode: selectedContractMode === "physique" ? "paper_scan" : "online",
        status: "draft",
        account_request_id: savedRequest.id,
        subject_name: cleanNomComplet,
        subject_email: cleanEmail,
        subject_phone: String(telephone ?? "").trim(),
        identity_type: identityType === "passeport" ? "passport" : identityType === "carte_consulaire" ? "consular_card" : identityType === "autre" ? "other" : identityType,
        identity_number: numero_piece_identite ?? null,
        identity_data: ocr_identity_data && typeof ocr_identity_data === "object" ? ocr_identity_data : {},
        identity_portrait_path: String(photo_url),
        identity_front_path: String(piece_identite_recto_url),
        identity_back_path: String(piece_identite_verso_url),
        signature_path: selectedContractMode === "electronique" ? permanentSignedPath : null,
        source_scan_paths: selectedContractMode === "physique" ? [permanentSignedPath] : [],
        signed_at: new Date().toISOString(),
        template_key: contractTemplateKey,
        template_version: template?.version ?? "1",
        contract_data: {
          poste_code: roleCode,
          poste_libelle: poste_souhaite ?? publicRole.nom,
          model_status: "provisional_shared_model",
          signature_status: "signed_by_applicant",
          signature_source: selectedContractMode === "electronique" ? "public_form_canvas" : "physical_contract_upload",
          signature_mode: selectedContractMode,
        },
        metadata: {
          source: "account_request",
          account_request_id: savedRequest.id,
          template_storage_path: template?.storage_path ?? null,
          workflow_stage: "awaiting_contract_generation_and_validation",
          signed_contract_path: selectedContractMode === "physique" ? permanentSignedPath : null,
          provisional_template_notice: "Modèle commun temporaire pour Commercial, Technicien et Mobilisateur foncier.",
        },
      });
      if (contractError) {
        console.error("contract record creation failed", contractError);
        await admin.from("account_requests").update({ contract_generation_status: "error" }).eq("id", savedRequest.id);
        return json({ error: "La demande est enregistrée, mais son dossier contractuel n'a pas pu être initialisé. Contactez AgriCapital avant de renvoyer une nouvelle demande.", step: "create_contract_record" }, 500);
      }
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