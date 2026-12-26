import { useCallback, useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { offlineUpdate, offlineUpsert } from "@/lib/offlineWrite";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { useToast } from "@/hooks/use-toast";
import { uploadFile, resolveStorageUrl } from "@/utils/storage";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import FileUploadVisual from "@/components/ui/file-upload-visual";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import CountryNationalitySelect from "@/components/common/CountryNationalitySelect";
import PieceTypeSelect from "@/components/common/PieceTypeSelect";
import { Badge } from "@/components/ui/badge";
import { getSafeErrorMessage } from "@/lib/safeError";
import GeographieCascade from "@/components/common/GeographieCascade";
import CommercialCombobox from "@/components/common/CommercialCombobox";
import { useSystemReferences } from "@/hooks/useSystemReferences";
import { EtapeRepresentantDynamique } from "@/components/forms/acquisition/EtapeRepresentantDynamique";

interface ClientFormProps { client?: any; onSuccess: () => void; onCancel: () => void; createMode?: boolean; readOnly?: boolean; lockCommercialAssignment?: boolean; publicMode?: boolean; initialCommercialPhone?: string; }

import { contractOverpayment, recalculateContract } from "@/lib/clientContract";
const upperName=(value:string)=>value.toLocaleUpperCase("fr-FR");

const CLIENT_COLUMNS = new Set([
  "civilite","nom","prenoms","date_naissance","lieu_naissance","statut_marital",
  "type_piece","numero_piece","date_delivrance_piece","telephone","telephone_secondaire","telephone_secondaire_indicatif","telephone_secondaire_local","telephone_principal_whatsapp","telephone_secondaire_whatsapp","whatsapp","email","domicile","domicile_residence",
  "district_id","region_id","departement_id","sous_prefecture_id","village_id","commercial_id","type_compte","banque_operateur",
  "numero_compte","nom_titulaire_compte","photo_profil_url","fichier_piece_url","fichier_piece_recto_url",
  "fichier_piece_verso_url","localite","nationalite","type_client","telephone_indicatif","telephone_local",
  "whatsapp_indicatif","whatsapp_local","latitude","longitude","total_hectares","superficie_ha","montant_total_contrat","paiement_initial_montant","mensualite_montant","offre_snapshot","formule_code","formule_nom","has_referrer","referrer_client_id","referrer_name_snapshot","referrer_phone_snapshot","referrer_identifier_snapshot","updated_by",
  "type_personne","numero_enregistrement","denomination_sociale","nature_organisation_code","forme_juridique_code","nombre_membres","responsable_legal_nom","responsable_legal_prenoms","responsable_legal_telephone"
]);

const ClientForm = ({ client, onSuccess, onCancel, createMode = false, readOnly = false, lockCommercialAssignment = false, publicMode = false, initialCommercialPhone = "" }: ClientFormProps) => {
  const navigate = useNavigate();
  const isBeneficiaryRecord = String(client?.id_unique || "").startsWith("AC_B");
  useEffect(() => {
    if (isBeneficiaryRecord && client?.id) navigate(`/beneficiaire-particulier/${encodeURIComponent(client.id)}`, { replace: true });
  }, [isBeneficiaryRecord, client?.id, navigate]);
  const { user } = useAuth();
  const { can } = usePermissions();
  const canEditClient = publicMode || (createMode ? can("clients.create") : can(client?.type_client === "beneficiaire_particulier" ? "clients.update_private_beneficiary" : "clients.update"));
  const [isEditing, setIsEditing] = useState(createMode || (!readOnly && canEditClient));
  const { toast } = useToast();
  const [form, setForm] = useState<any>(() => ({ ...(client || {}) }));
  const [loading, setLoading] = useState(false);
  const [commercialPhone, setCommercialPhone] = useState(initialCommercialPhone.replace(/[^0-9]/g, ""));
  const [hasReferrer, setHasReferrer] = useState(Boolean(client?.has_referrer));
  const [referrerClientId, setReferrerClientId] = useState<string | null>(client?.referrer_client_id || null);
  const [referrerMatches, setReferrerMatches] = useState<any[]>([]);
  const [referrerName, setReferrerName] = useState("");
  const [referrerPhone, setReferrerPhone] = useState("");
  const [referrerIdentifier, setReferrerIdentifier] = useState("");
  const [catalogFormulas, setCatalogFormulas] = useState<any[]>([]);
  const [overpayment, setOverpayment] = useState<{ paid: number; total: number; credit: number; previousSurface: number } | null>(null);
  const [photoFile, setPhotoFile] = useState<File | null>(null);
  const [pieceRectoFile, setPieceRectoFile] = useState<File | null>(null);
  const [pieceVersoFile, setPieceVersoFile] = useState<File | null>(null);
  const [photoPreview, setPhotoPreview] = useState("");
  const [storedPhotoPreview, setStoredPhotoPreview] = useState("");
  const [storedRectoPreview, setStoredRectoPreview] = useState("");
  const [storedVersoPreview, setStoredVersoPreview] = useState("");
  const [pieceRectoPreview, setPieceRectoPreview] = useState("");
  const [pieceVersoPreview, setPieceVersoPreview] = useState("");
  const [contractFile, setContractFile] = useState<File | null>(null);
  const [contractPreview, setContractPreview] = useState("");
  const [storedContractPreview, setStoredContractPreview] = useState("");
  const [contractDocument, setContractDocument] = useState<any>(null);
  const { byCategory: refs } = useSystemReferences(["civilite","statut_marital","type_personne","nature_organisation"]);

  const setField = (key: string, value: any) => setForm((x: any) => ({ ...x, [key]: value }));
  const updateRep = useCallback((data: any) => setForm((x: any) => ({ ...x, ...data })), []);
  const [representativeId, setRepresentativeId] = useState<string | null>(null);
  const typePersonne: string = form.type_personne || "personne_physique";
  const isOrganisation = typePersonne === "personne_morale";
  const isFamily = typePersonne === "famille_informelle";
  const isPhysical = !isOrganisation && !isFamily;
  const representativeRequired = isOrganisation || isFamily;
  const hasRepresentative = representativeRequired || Boolean(form.has_representant);

  // Charge le représentant / cotitulaire / mandataire déjà enregistré.
  useEffect(() => {
    if (!client?.id || createMode || publicMode) return;
    let cancelled = false;
    void (async () => {
      const { data } = await (supabase as any).from("client_cotitulaires_mandataires").select("*").eq("client_id", client.id).order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (cancelled || !data) return;
      setRepresentativeId(data.id);
      setForm((x: any) => ({
        ...x, has_representant: true, has_cotitulaire: true,
        representant_type: data.type_relation || x.representant_type, representant_lien: data.lien_client || "", representant_civilite: data.civilite || "",
        representant_nom: data.nom || "", representant_prenoms: data.prenoms || "", representant_date_naissance: data.date_naissance || "",
        representant_lieu_naissance: data.lieu_naissance || "", representant_nationalite: data.nationalite || "",
        representant_type_piece: data.type_piece || "", representant_numero_piece: data.numero_piece || "", representant_date_delivrance: data.date_delivrance_piece || "",
        representant_telephone: data.telephone || "", representant_telephone_indicatif: data.telephone_indicatif || "", representant_telephone_local: data.telephone_local || "",
        representant_whatsapp: data.whatsapp || "", representant_whatsapp_indicatif: data.whatsapp_indicatif || "", representant_whatsapp_local: data.whatsapp_local || "",
        representant_email: data.email || "", representant_adresse: data.adresse || "",
      }));
    })();
    return () => { cancelled = true; };
  }, [client?.id, createMode, publicMode]);

  // Valide les informations propres au type de client (organisation, famille, représentant).
  const typeValidationMessage = (): string | null => {
    if (isOrganisation && !String(form.denomination_sociale || "").trim()) return "La dénomination sociale est obligatoire pour une personne morale.";
    if (isOrganisation && !form.nature_organisation_code) return "La nature de l’organisation est obligatoire.";
    if (isFamily && !String(form.denomination_sociale || "").trim()) return "Le nom du groupe ou de la famille est obligatoire.";
    if (isPhysical && (!String(form.nom || "").trim() || !String(form.prenoms || "").trim())) return "Le nom et le prénom sont obligatoires.";
    if (hasRepresentative) {
      if (!String(form.representant_nom || "").trim() || !String(form.representant_prenoms || "").trim()) return "Le nom et les prénoms du représentant, cotitulaire ou mandataire sont obligatoires.";
      if (!form.representant_type) return "Choisissez la qualité du représentant, cotitulaire ou mandataire.";
      if (!String(form.representant_telephone || "").trim()) return "Le téléphone du représentant, cotitulaire ou mandataire est obligatoire.";
    }
    return null;
  };

  // Enregistre le représentant, le cotitulaire ou le mandataire et ses pièces.
  const saveRepresentative = async (clientId: string): Promise<string[]> => {
    const problems: string[] = [];
    if (!hasRepresentative || !user) return problems;
    const id = representativeId || crypto.randomUUID();
    const { data: row, error } = await (supabase as any).from("client_cotitulaires_mandataires").upsert({
      id, client_id: clientId,
      type_relation: form.representant_type || (isOrganisation ? "representant_legal" : isFamily ? "representant_principal" : "cotitulaire"),
      lien_client: form.representant_lien || null, civilite: form.representant_civilite || null,
      nom: String(form.representant_nom || "").trim(), prenoms: String(form.representant_prenoms || "").trim(),
      date_naissance: form.representant_date_naissance || null, lieu_naissance: form.representant_lieu_naissance || null, nationalite: form.representant_nationalite || null,
      type_piece: form.representant_type_piece || null, numero_piece: form.representant_numero_piece || null, date_delivrance_piece: form.representant_date_delivrance || null,
      telephone_indicatif: form.representant_telephone_indicatif || null, telephone_local: form.representant_telephone_local || null, telephone: form.representant_telephone || null,
      whatsapp_indicatif: form.representant_whatsapp_indicatif || null, whatsapp_local: form.representant_whatsapp_local || null, whatsapp: form.representant_whatsapp || null,
      email: form.representant_email || null, adresse: form.representant_adresse || null, actif: true, created_by: user.id, updated_by: user.id,
    }, { onConflict: "id" }).select("id").single();
    if (error || !row) throw error || new Error("Représentant non enregistré.");
    setRepresentativeId(row.id);
    const media: Record<string, string> = {};
    for (const [field, column, bucket] of [
      ["representant_photo_profil", "photo_profil_url", "photos-profils"],
      ["representant_piece_recto", "piece_recto_url", "pieces-identite"],
      ["representant_piece_verso", "piece_verso_url", "pieces-identite"],
    ] as const) {
      const file = form[field + "_file"];
      if (!(file instanceof File)) continue;
      try {
        const up = await uploadFile(bucket, file, `${user.id}/clients/${clientId}/representant`, "representant-" + field, { table: "client_cotitulaires_mandataires", record_id: row.id, column, field });
        if (!up?.path) throw new Error("upload");
        media[column] = up.path;
      } catch { problems.push(field); }
    }
    if (Object.keys(media).length) {
      const { error: mediaError } = await (supabase as any).from("client_cotitulaires_mandataires").update({ ...media, updated_by: user.id }).eq("id", row.id);
      if (mediaError) problems.push("rattachement des pièces du représentant");
    }
    return problems;
  };

  // Les champs d'identité dépendent du type : une organisation porte sa dénomination, pas un nom de personne.
  const applyTypeIdentity = (payload: Record<string, any>) => {
    payload.type_personne = typePersonne;
    if (isPhysical) return;
    const name = String(form.denomination_sociale || "").trim().toLocaleUpperCase("fr-FR");
    payload.denomination_sociale = name;
    payload.nom = name;
    payload.prenoms = null;
    payload.nom_complet = name;
    payload.responsable_legal_nom = String(form.representant_nom || form.responsable_legal_nom || "").trim() || null;
    payload.responsable_legal_prenoms = String(form.representant_prenoms || form.responsable_legal_prenoms || "").trim() || null;
    payload.responsable_legal_telephone = String(form.representant_telephone || form.responsable_legal_telephone || "").trim() || null;
  };

  // Conserver un nouveau dossier tant qu'il est incomplet, mais vider
  // intégralement le formulaire après une création confirmée.
  const resetCreateForm = () => {
    setForm({});
    setIsEditing(publicMode || createMode || (!readOnly && canEditClient));
    setCommercialPhone(initialCommercialPhone.replace(/[^0-9]/g, ""));
    setHasReferrer(false);
    setReferrerClientId(null);
    setReferrerMatches([]);
    setReferrerName("");
    setReferrerPhone("");
    setReferrerIdentifier("");
    setOverpayment(null);
    setPhotoFile(null);
    setPieceRectoFile(null);
    setPieceVersoFile(null);
    setPhotoPreview("");
    setStoredPhotoPreview("");
    setPieceRectoPreview("");
    setStoredRectoPreview("");
    setPieceVersoPreview("");
    setStoredVersoPreview("");
    setContractFile(null);
    setContractPreview("");
    setStoredContractPreview("");
    setContractDocument(null);
    setLoading(false);
  };

  const selectReferrer = (match: any) => {
    setReferrerClientId(match.id);
    setReferrerName(match.nom_complet || "");
    setReferrerPhone(match.telephone || "");
    setReferrerIdentifier(match.id_unique || match.numero_contrat || "");
    setReferrerMatches([]);
  };

  const searchReferrers = async () => {
    if (!hasReferrer) return;
    const identifier = referrerIdentifier.trim();
    const phone = referrerPhone.replace(/[^0-9]/g, "");
    const name = referrerName.trim();
    const requests: Promise<any>[] = [];
    if (identifier) {
      const safeIdentifier = identifier.replace(/[,().]/g, "");
      requests.push((supabase as any).from("clients").select("id,id_unique,nom_complet,telephone,numero_contrat")
        .or(`id_unique.eq.${safeIdentifier},numero_contrat.eq.${safeIdentifier}`).limit(8));
    }
    if (phone.length >= 6) requests.push((supabase as any).from("clients").select("id,id_unique,nom_complet,telephone,numero_contrat")
      .ilike("telephone", `%${phone.slice(-8)}%`).limit(8));
    if (name.length >= 3) requests.push((supabase as any).from("clients").select("id,id_unique,nom_complet,telephone,numero_contrat")
      .ilike("nom_complet", `%${name}%`).limit(8));
    if (!requests.length) { setReferrerMatches([]); return; }
    const results = await Promise.all(requests);
    const unique = new Map<string, any>();
    for (const result of results) {
      if (result.error) throw result.error;
      for (const row of result.data || []) unique.set(row.id, row);
    }
    const matches = [...unique.values()];
    setReferrerMatches(matches);
    if (matches.length === 1) selectReferrer(matches[0]);
    else setReferrerClientId(null);
  };

  // Reuse du composant d'édition entre deux clients : ne jamais conserver les
  // valeurs ou les médias du client précédent lorsque l'identifiant change.
  useEffect(() => {
    setForm({ ...(client || {}) });
    setCommercialPhone(initialCommercialPhone.replace(/[^0-9]/g, ""));
    setIsEditing(publicMode || createMode || (!readOnly && canEditClient));
    setHasReferrer(Boolean(client?.has_referrer));
    setReferrerClientId(client?.referrer_client_id || null);
    setReferrerName(client?.referrer_name_snapshot || "");
    setReferrerPhone(client?.referrer_phone_snapshot || "");
    setReferrerIdentifier(client?.referrer_identifier_snapshot || "");
    setReferrerMatches([]);
    setPhotoFile(null);
    setPieceRectoFile(null);
    setPieceVersoFile(null);
    setPhotoPreview("");
    setStoredPhotoPreview("");
    setPieceRectoPreview("");
    setStoredRectoPreview("");
    setPieceVersoPreview("");
    setStoredVersoPreview("");
    setContractFile(null);
    setContractPreview("");
    setStoredContractPreview("");
    setContractDocument(null);
    setOverpayment(null);
    setLoading(false);
  }, [client?.id, readOnly, canEditClient, publicMode, createMode, initialCommercialPhone]);

  useEffect(() => {
    let active = true;
    const loadStoredPreviews = async () => {
      const [photo, recto, verso] = await Promise.all([
        resolveStorageUrl("photos-profils", client?.photo_profil_url || null),
        resolveStorageUrl("pieces-identite", client?.fichier_piece_recto_url || null),
        resolveStorageUrl("pieces-identite", client?.fichier_piece_verso_url || null),
      ]);
      let storedContract = null;
      let contractUrl = "";
      if (client?.id) {
        const { data: contractRows, error: contractError } = await (supabase as any)
          .from("documents_acquisition")
          .select("id,client_id,type_document,code_document,categorie,source_contractuelle,fichier_url,statut,metadata,created_at")
          .eq("client_id", client.id)
          .eq("type_document", "fiche_contrat")
          .order("created_at", { ascending: false })
          .limit(1);
        if (!contractError && contractRows?.length) {
          storedContract = contractRows[0];
          const bucket = storedContract.metadata?.storage_bucket || "documents";
          contractUrl = await resolveStorageUrl(bucket, storedContract.fichier_url) ||
            await resolveStorageUrl("documents-fonciers", storedContract.fichier_url) ||
            await resolveStorageUrl("documents", storedContract.fichier_url) || "";
        }
      }
      if (active) {
        setStoredPhotoPreview(photo || "");
        setStoredRectoPreview(recto || "");
        setStoredVersoPreview(verso || "");
        setContractDocument(storedContract);
        setStoredContractPreview(contractUrl);
      }
    };
    void loadStoredPreviews();
    return () => { active = false; };
  }, [client?.id, client?.photo_profil_url, client?.fichier_piece_recto_url, client?.fichier_piece_verso_url]);



  // Une fiche client existante lit uniquement son instantané contractuel.
  // Le catalogue courant ne doit jamais recalculer ni réécrire une vente historique.
  const offerSnapshot = form.offre_snapshot && typeof form.offre_snapshot === "object"
    ? form.offre_snapshot : (client?.offre_snapshot || {});
  const snapshotContract = offerSnapshot.contract && typeof offerSnapshot.contract === "object" ? offerSnapshot.contract : {};
  const snapshotFormula = offerSnapshot.formula && typeof offerSnapshot.formula === "object" ? offerSnapshot.formula : {};
  const formulaConfiguration = snapshotFormula.configuration && typeof snapshotFormula.configuration === "object"
    ? snapshotFormula.configuration : {};
  const offer = offerSnapshot.offer && typeof offerSnapshot.offer === "object" ? offerSnapshot.offer
    : (form.offre_id ? { id: form.offre_id, nom: form.formule_nom || form.famille_offre || "Offre enregistrée",
        code: form.famille_offre || form.parcours_code || "", famille_offre: form.famille_offre,
        parcours_code: form.parcours_code, formules_configuration: [] }
      : (form.paiement_personnalise && Object.keys(form.paiement_personnalise).length
        ? { nom: form.formule_nom || "Offre personnalisée", code: form.formule_code || "PERSONNALISEE" } : null));
  const snapshotFormulas = Array.isArray(offer?.formules_configuration) ? offer.formules_configuration : [];
  useEffect(() => {
    let active = true;
    const loadFormulaCatalog = async () => {
      const offerId = form.offre_id || offerSnapshot?.offer?.id || client?.offre_id;
      if (!offerId) { setCatalogFormulas([]); return; }
      // Un instantané client contient souvent uniquement la formule choisie à l'origine.
      // Il ne constitue donc pas le catalogue complet des formules autorisées.
      const { data, error } = await (supabase as any).from("offres")
        .select("formules_configuration,actif").eq("id", offerId).maybeSingle();
      if (active && !error && data?.actif && Array.isArray(data?.formules_configuration)) {
        setCatalogFormulas(data.formules_configuration.filter((item: any) => item?.code && item?.nom));
      } else if (active && (error || !data?.actif)) {
        setCatalogFormulas([]);
      }
    };
    void loadFormulaCatalog();
    return () => { active = false; };
  }, [client?.id, form.offre_id, offerSnapshot?.offer?.id]);
  // Le catalogue apporte les autres formules ; l'instantané conserve la formule
  // historique et ses tarifs pour ne jamais réécrire le contrat d'origine.
  const availableFormulas = [
    ...snapshotFormulas,
    ...catalogFormulas.filter((item: any) => !snapshotFormulas.some((saved: any) => saved?.code === item?.code)),
  ];
  const currentFormulaCode = form.formule_code || snapshotFormula.code || "";
  const selectedFormula = currentFormulaCode === snapshotFormula.code && Object.keys(formulaConfiguration).length
    ? { ...formulaConfiguration, code: currentFormulaCode, nom: snapshotFormula.nom || formulaConfiguration.nom }
    : availableFormulas.find((item: any) => item?.code === currentFormulaCode) ||
      (currentFormulaCode ? { ...formulaConfiguration, code: currentFormulaCode,
        nom: snapshotFormula.nom || form.formule_nom || formulaConfiguration.nom } : null);
  const originalFormulaCode = snapshotFormula.code || client?.formule_code || "";
  const formulaChanged = Boolean(originalFormulaCode && currentFormulaCode && currentFormulaCode !== originalFormulaCode);
  const snapshotSurface = Math.max(Number(snapshotContract.superficie_ha ?? client?.superficie_ha ?? client?.total_hectares ?? 0), 0);
  const hectares = Math.max(Number(form.total_hectares ?? form.superficie_ha ?? snapshotSurface), 0);
  // Les prix proviennent exclusivement de l'instantané enregistré à la souscription.
  const originalSurface = snapshotSurface > 0 ? snapshotSurface : Math.max(Number(client?.superficie_ha ?? client?.total_hectares ?? 0), 0);
  const originalTotal = Number(snapshotContract.montant_total_contrat ?? client?.montant_total_contrat ?? form.montant_total_contrat ?? 0);
  const originalInitial = Number(snapshotContract.paiement_initial_montant ?? client?.paiement_initial_montant ?? form.paiement_initial_montant ?? 0);
  const originalMonthly = Number(snapshotContract.mensualite_montant ?? client?.mensualite_montant ?? form.mensualite_montant ?? 0);
  // Lorsqu'une formule change, chaque tarif doit exister dans l'instantané
  // historique de cette offre. Ne jamais compléter une donnée manquante avec
  // le prix de l'ancienne formule ou le catalogue courant.
  const frozenMonthlyPerHa = Number(selectedFormula?.mensualite_par_ha ?? 0);
  const frozenDuration = Math.max(0, Number(selectedFormula?.duree_paiement_mois ?? snapshotContract.duree_paiement_mois ?? offer?.duree_paiement_mois ?? 0));
  const frozenTotalPerHa = Number(selectedFormula?.montant_total_par_ha ?? selectedFormula?.montant_cash_par_ha ?? 0);
  // Les anciennes configurations PalmInvest/TerraPalm ne stockaient pas toujours
  // le paiement initial par hectare : il correspond au total moins les mensualités.
  const frozenInitialPerHa = selectedFormula?.montant_pi_par_ha != null
    ? Number(selectedFormula.montant_pi_par_ha)
    : Math.max(0, frozenTotalPerHa - frozenMonthlyPerHa * frozenDuration);
  const hasHistoricalFormulaPricing = Boolean(selectedFormula)
    && frozenTotalPerHa > 0
    && selectedFormula?.mensualite_par_ha != null
    && frozenDuration > 0;
  const formulaPricingComplete = !formulaChanged || (
    hasHistoricalFormulaPricing
    && Number.isFinite(frozenTotalPerHa) && frozenTotalPerHa > 0
    && Number.isFinite(frozenInitialPerHa) && frozenInitialPerHa >= 0
    && Number.isFinite(frozenMonthlyPerHa) && frozenMonthlyPerHa >= 0
    && frozenDuration > 0
  );
  const recalculated = recalculateContract(
    { surface: originalSurface, total: originalTotal, initial: originalInitial, monthly: originalMonthly },
    hectares,
    formulaChanged ? { totalPerHa: frozenTotalPerHa, initialPerHa: frozenInitialPerHa, monthlyPerHa: frozenMonthlyPerHa } : null,
  );
  const recalculatedTotal = recalculated.total;
  const recalculatedInitial = recalculated.initial;
  const recalculatedMonthly = recalculated.monthly;
  const formatContractAmount = (value: number) => new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 0 }).format(value) + " FCFA";

  const isBeneficiary = form.type_client === "beneficiaire_particulier";

  const onSubmit = async (confirmedOverpayment = false) => {
    if (publicMode) {
      const publicProblem = typeValidationMessage();
      if (!commercialPhone.trim() || !form.telephone?.trim() || publicProblem) {
        toast({variant:"destructive",title:"Informations incomplètes",description:publicProblem || "Le téléphone du client et celui du commercial sont obligatoires."}); return;
      }
      setLoading(true);
      try {
        const payload: Record<string, any> = {};
        for (const key of CLIENT_COLUMNS) if (key !== "commercial_id" && key !== "updated_by" && key in form) payload[key]=form[key];
        if (isPhysical) { payload.nom=String(form.nom).trim(); payload.prenoms=String(form.prenoms).trim(); payload.nom_complet=[payload.nom,payload.prenoms].join(" "); }
        applyTypeIdentity(payload);
        const representantPayload = hasRepresentative ? {
          type_relation: form.representant_type || null, lien_client: form.representant_lien || null, civilite: form.representant_civilite || null,
          nom: String(form.representant_nom || "").trim(), prenoms: String(form.representant_prenoms || "").trim(),
          date_naissance: form.representant_date_naissance || null, lieu_naissance: form.representant_lieu_naissance || null, nationalite: form.representant_nationalite || null,
          type_piece: form.representant_type_piece || null, numero_piece: form.representant_numero_piece || null, date_delivrance_piece: form.representant_date_delivrance || null,
          telephone_indicatif: form.representant_telephone_indicatif || null, telephone_local: form.representant_telephone_local || null, telephone: form.representant_telephone || null,
          whatsapp_indicatif: form.representant_whatsapp_indicatif || null, whatsapp_local: form.representant_whatsapp_local || null, whatsapp: form.representant_whatsapp || null,
          email: form.representant_email || null, adresse: form.representant_adresse || null,
        } : {};
        const {data,error}=await (supabase as any).rpc("submit_public_client_intake",{p_client_payload:payload,p_commercial_phone:commercialPhone.trim(),p_referrer:{enabled:hasReferrer,name:referrerName,phone:referrerPhone,identifier:referrerIdentifier},p_representant:representantPayload});
        if(error) throw error;
        toast({title:"Dossier transmis",description:"Votre dossier est maintenant dans la file habituelle de validation AgriCapital."});
        resetCreateForm();
        onSuccess();
      } catch(error:any) { toast({variant:"destructive",title:"Transmission impossible",description:getSafeErrorMessage(error)}); }
      finally {setLoading(false);}
      return;
    }

    if (createMode) {
      if (!canEditClient || !user) {
        toast({ variant: "destructive", title: "Accès refusé", description: "Votre compte ne dispose pas de la permission de création de clients." });
        return;
      }
      if (!String(form.telephone || "").trim()) {
        toast({ variant: "destructive", title: "Informations incomplètes", description: "Le téléphone est obligatoire." });
        return;
      }
      const typeProblem = typeValidationMessage();
      if (typeProblem) { toast({ variant: "destructive", title: "Informations incomplètes", description: typeProblem }); return; }
      setLoading(true);
      try {
        const newClientId = crypto.randomUUID();
        const payload: Record<string, any> = {};
        for (const key of CLIENT_COLUMNS) if (key in form && key !== "updated_by") payload[key] = form[key];
        Object.assign(payload, {
          id: newClientId,
          nom: String(form.nom).trim().toLocaleUpperCase("fr-FR"),
          prenoms: String(form.prenoms).trim(),
          nom_complet: [String(form.nom).trim(), String(form.prenoms).trim()].filter(Boolean).join(" "),
          telephone: String(form.telephone).trim(),
          commercial_id: form.commercial_id || null,
          created_by: user.id,
          updated_by: user.id,
          validation_statut: "a_valider",
          validation_demande_at: new Date().toISOString(),
          has_referrer: hasReferrer,
          referrer_client_id: hasReferrer ? referrerClientId : null,
          referrer_name_snapshot: hasReferrer ? (referrerName.trim() || null) : null,
          referrer_phone_snapshot: hasReferrer ? (referrerPhone.trim() || null) : null,
          referrer_identifier_snapshot: hasReferrer ? (referrerIdentifier.trim() || null) : null,
          whatsapp: form.telephone_principal_whatsapp ? form.telephone : form.telephone_secondaire_whatsapp ? (form.telephone_secondaire || null) : null,
        });
        applyTypeIdentity(payload);
        const { data: created, error: createError } = await (supabase as any).from("clients").insert(payload).select("id,id_unique").single();
        if (createError) throw createError;

        const uploaded: Record<string, string> = {};
        const uploadErrors: string[] = [];
        const uploadOne = async (bucket: string, file: File | null, field: string, column: string) => {
          if (!file) return;
          try {
            const result = await uploadFile(bucket, file, `${user.id}/clients/${newClientId}`, undefined, { table: "clients", record_id: newClientId, column, field });
            if (!result?.path) throw new Error("Upload non confirmé");
            uploaded[column] = result.path;
          } catch { uploadErrors.push(field); }
        };
        await Promise.all([
          uploadOne("photos-profils", photoFile, "photo_profil", "photo_profil_url"),
          uploadOne("pieces-identite", pieceRectoFile, "piece_recto", "fichier_piece_recto_url"),
          uploadOne("pieces-identite", pieceVersoFile, "piece_verso", "fichier_piece_verso_url"),
        ]);
        if (Object.keys(uploaded).length) {
          const { error: mediaError } = await (supabase as any).from("clients").update({ ...uploaded, updated_by: user.id }).eq("id", newClientId);
          if (mediaError) uploadErrors.push("rattachement des pièces");
        }
        try { uploadErrors.push(...await saveRepresentative(newClientId)); } catch { uploadErrors.push("représentant"); }
        if (contractFile) {
          try {
            const contractId = crypto.randomUUID();
            const upload = await uploadFile("documents", contractFile, `${user.id}/clients/${newClientId}/contrats`, undefined, { table: "documents_acquisition", record_id: contractId, column: "fichier_url", field: "fiche_contrat" });
            if (!upload?.path) throw new Error("Upload non confirmé");
            const { error: docError } = await (supabase as any).from("documents_acquisition").insert({
              id: contractId, client_id: newClientId, type_document: "fiche_contrat", code_document: "fiche_contrat",
              categorie: "souscription", obligatoire: false, source_contractuelle: "fiche_contrat", fichier_url: upload.path,
              statut: "en_attente", uploaded_by: user.id, metadata: { libelle: "Contrat", source_formulaire: "client", storage_bucket: "documents" },
            });
            if (docError) uploadErrors.push("contrat");
          } catch { uploadErrors.push("contrat"); }
        }
        toast({
          title: uploadErrors.length ? "Client créé — pièces à compléter" : "Client créé",
          description: uploadErrors.length ? `La fiche ${created?.id_unique || ""} est enregistrée, mais certaines pièces n'ont pas pu être rattachées : ${uploadErrors.join(", ")}.` : `La fiche ${created?.id_unique || ""} est enregistrée et transmise à la validation.`,
          variant: uploadErrors.length ? "destructive" : "default",
        });
        resetCreateForm();
        onSuccess();
      } catch (error: any) {
        toast({ variant: "destructive", title: "Création impossible", description: getSafeErrorMessage(error) });
      } finally {
        setLoading(false);
      }
      return;
    }

    if (!canEditClient) {
      toast({ variant: "destructive", title: "Accès refusé", description: "Votre compte ne dispose pas de la permission de modification de cette fiche." });
      return;
    }
    if (!user || !client?.id) return;
    const editTypeProblem = typeValidationMessage();
    if (editTypeProblem) { toast({ variant: "destructive", title: "Informations incomplètes", description: editTypeProblem }); return; }
    const previousSurface = Math.max(Number(client?.superficie_ha ?? client?.total_hectares ?? originalSurface), 0);
    const surfaceChanged = !isBeneficiary && Boolean(offer) && hectares > 0 && Math.abs(hectares - previousSurface) > 0.0001;
    const contractChanged = surfaceChanged || formulaChanged;
    if (formulaChanged && !formulaPricingComplete) {
      toast({ variant: "destructive", title: "Tarif historique indisponible", description: "La formule choisie ne contient pas tous les paramètres tarifaires enregistrés à la souscription. Aucune modification n'a été enregistrée." });
      return;
    }
    if (contractChanged && !confirmedOverpayment) {
      const { data: payments, error: paymentsError } = await (supabase as any)
        .from("paiements").select("montant,montant_paye").eq("client_id", client.id).eq("statut", "valide");
      if (paymentsError) {
        toast({ variant: "destructive", title: "Vérification des versements impossible", description: "La modification est suspendue tant que le total des versements validés ne peut pas être vérifié." });
        return;
      }
      const paid = (payments || []).reduce((sum: number, payment: any) => {
        const actualPaid = Number(payment.montant_paye);
        return sum + (Number.isFinite(actualPaid) && actualPaid > 0 ? actualPaid : Number(payment.montant || 0));
      }, 0);
      const credit = contractOverpayment(paid, recalculatedTotal);
      if (credit > 0) {
        setOverpayment({ paid, total: recalculatedTotal, credit, previousSurface });
        return;
      }
    }
    setLoading(true);
    try {
      let photo_profil_url = form.photo_profil_url || null;
      let fichier_piece_recto_url = form.fichier_piece_recto_url || null;
      let fichier_piece_verso_url = form.fichier_piece_verso_url || null;
      let filesQueued = false;

      if (photoFile) {
        const result = await uploadFile("photos-profils", photoFile, `${user.id}/clients/${client.id}`, undefined, { table: "clients", record_id: client.id, column: "photo_profil_url", field: "photo_profil" });
        if (!result?.path) throw new Error("La photo de profil n’a pas été enregistrée. Réessayez.");
        photo_profil_url = result.path;
        filesQueued ||= result.queued;
      }
      if (pieceRectoFile) {
        const result = await uploadFile("pieces-identite", pieceRectoFile, `${user.id}/clients/${client.id}`, undefined, { table: "clients", record_id: client.id, column: "fichier_piece_recto_url", field: "piece_recto" });
        if (!result?.path) throw new Error("Le recto de la pièce d’identité n’a pas été enregistré. Réessayez.");
        fichier_piece_recto_url = result.path;
        filesQueued ||= result.queued;
      }
      if (pieceVersoFile) {
        const result = await uploadFile("pieces-identite", pieceVersoFile, `${user.id}/clients/${client.id}`, undefined, { table: "clients", record_id: client.id, column: "fichier_piece_verso_url", field: "piece_verso" });
        if (!result?.path) throw new Error("Le verso de la pièce d’identité n’a pas été enregistré. Réessayez.");
        fichier_piece_verso_url = result.path;
        filesQueued ||= result.queued;
      }

      if (contractFile) {
        const contractId = contractDocument?.id || crypto.randomUUID();
        const contractUpload = await uploadFile("documents", contractFile, `${user.id}/clients/${client.id}/contrats`, undefined, {
          table: "documents_acquisition", record_id: contractId, column: "fichier_url", field: "fiche_contrat",
        });
        if (!contractUpload?.path) throw new Error("Le contrat n’a pas été enregistré. Réessayez.");
        filesQueued ||= contractUpload.queued;
        const { data: savedContract, error: contractSaveError, offline: contractOffline } = await offlineUpsert("documents_acquisition", {
          id: contractId,
          client_id: client.id,
          type_document: "fiche_contrat",
          code_document: "fiche_contrat",
          categorie: "souscription",
          obligatoire: false,
          source_contractuelle: "fiche_contrat",
          fichier_url: contractUpload.path,
          statut: "en_attente",
          uploaded_by: user.id,
          metadata: { libelle: "Contrat", source_formulaire: "client", storage_bucket: "documents" },
        });
        if (contractSaveError) throw contractSaveError;
        if (!savedContract) throw new Error("Le fichier a été envoyé, mais son rattachement au dossier client n’a pas été confirmé.");
        setContractDocument(savedContract);
        setStoredContractPreview(await resolveStorageUrl("documents", contractUpload.path) || "");
        setContractFile(null);
        setContractPreview("");
        filesQueued ||= contractOffline;
      }

      // IMPORTANT : seules les colonnes métier de clients sont envoyées.
      // Les relations chargées pour l'affichage ne doivent jamais être réinjectées dans UPDATE.
      const clientPayload: any = {};
      for (const key of CLIENT_COLUMNS) if (key in form) clientPayload[key] = form[key];
      clientPayload.photo_profil_url = photo_profil_url;
      clientPayload.fichier_piece_recto_url = fichier_piece_recto_url;
      clientPayload.fichier_piece_verso_url = fichier_piece_verso_url;
      clientPayload.nom = String(form.nom || "").trim();
      clientPayload.nom_complet = [clientPayload.nom, form.prenoms].filter(Boolean).join(" ").trim();
      applyTypeIdentity(clientPayload);
      if (!isBeneficiary && offer && hectares > 0) {
        clientPayload.formule_code = currentFormulaCode || null;
        clientPayload.formule_nom = selectedFormula?.nom || form.formule_nom || null;
        clientPayload.total_hectares = hectares;
        clientPayload.superficie_ha = hectares;
        clientPayload.metadata = {
          ...((form.metadata && typeof form.metadata === "object") ? form.metadata : client?.metadata || {}),
          surface_contractuelle_ha: hectares,
        };
        clientPayload.montant_total_contrat = recalculatedTotal;
        clientPayload.paiement_initial_montant = recalculatedInitial;
        clientPayload.mensualite_montant = recalculatedMonthly;
        clientPayload.offre_snapshot = {
          ...offerSnapshot,
          contract: {
            ...snapshotContract,
            superficie_ha: hectares,
            montant_total_contrat: recalculatedTotal,
            paiement_initial_montant: recalculatedInitial,
            mensualite_montant: recalculatedMonthly,
            montant_total_par_ha: hectares > 0 ? recalculatedTotal / hectares : 0,
            montant_pi_par_ha: hectares > 0 ? recalculatedInitial / hectares : 0,
            mensualite_par_ha: hectares > 0 ? recalculatedMonthly / hectares : 0,
          },
          formula: formulaChanged ? { ...snapshotFormula, code: currentFormulaCode, nom: selectedFormula?.nom || currentFormulaCode, configuration: selectedFormula } : snapshotFormula,
          snapshot_at: new Date().toISOString(),
        };
      }
      clientPayload.whatsapp = form.telephone_principal_whatsapp ? form.telephone : form.telephone_secondaire_whatsapp ? (form.telephone_secondaire || null) : null;
      clientPayload.has_referrer = hasReferrer;
      clientPayload.referrer_client_id = hasReferrer ? referrerClientId : null;
      clientPayload.referrer_name_snapshot = hasReferrer ? (referrerName.trim() || null) : null;
      clientPayload.referrer_phone_snapshot = hasReferrer ? (referrerPhone.trim() || null) : null;
      clientPayload.referrer_identifier_snapshot = hasReferrer ? (referrerIdentifier.trim() || null) : null;
      clientPayload.updated_by = user.id;
      if (client?.validation_statut === "modification_demandee") {
        clientPayload.validation_statut = "a_valider";
        clientPayload.validation_commentaire = null;
        clientPayload.validation_demande_at = null;
        clientPayload.validation_at = null;
      }

      const { error, offline: clientOffline } = await offlineUpdate("clients", client.id, clientPayload);
      if (error) throw error;
      const representativeProblems = await saveRepresentative(client.id);
      if (representativeProblems.length) toast({ variant: "destructive", title: "Représentant : pièces à compléter", description: representativeProblems.join(", ") });
      filesQueued ||= clientOffline;

      toast({
        title: filesQueued ? "Enregistrement en attente de synchronisation" : "Dossier mis à jour",
        description: filesQueued
          ? "Les modifications et/ou fichiers ont été conservés dans la file locale. La synchronisation les transmettra au serveur dès que possible."
          : `${clientPayload.nom_complet || "Le Client"} a été modifié avec succès.`,
      });
      if (readOnly) setIsEditing(false);
      onSuccess();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Modification impossible", description: getSafeErrorMessage(error) });
    } finally {
      setLoading(false);
    }
  };

  const fileUpload = (
    label: string,
    field: string,
    file: File | null,
    current: string | null,
    currentPreview: string,
    onSelect: (f: File | null) => void,
    onPreview: (s: string) => void,
    ocr = false
  ) => (
    <FileUploadVisual
      label={label}
      field={field}
      accept="image/*,.pdf"
      currentFile={file}
      currentPreview={currentPreview}
      existingPreview={field === "photo_profil" ? storedPhotoPreview : field === "piece_recto" ? storedRectoPreview : storedVersoPreview}
      onFileChange={(_, f, p) => { onSelect(f); onPreview(p); }}
      onIdentityDataDetected={ocr ? data => {
        const fields:[string,string][]=[["type_piece","type_piece"],["nom","nom"],["prenoms","prenoms"],["date_naissance","date_naissance"],["lieu_naissance","lieu_naissance"],["numero_piece","numero_piece"]];
        for(const [source,target] of fields){if(data[source]&&!String(form[target]||"").trim())setField(target,data[source]);}
      } : undefined}
      onIdentityNumberDetected={ocr ? n => { if (!String(form.numero_piece || "").trim()) setField("numero_piece", n); } : undefined} silentOcr={ocr}
      identityDocumentType={form.type_piece}
      compact
    />
  );
  if (isBeneficiaryRecord) return <div className="p-4 text-sm text-muted-foreground">Ouverture de la fiche bénéficiaire…</div>;

  return (
    <div className="space-y-3">
      {!publicMode && readOnly && <div className="flex items-center justify-between gap-3 rounded-lg border bg-muted/20 p-3"><div><p className="font-semibold">Fiche complète du client</p><p className="text-xs text-muted-foreground">{isEditing ? "Mode modification activé" : "Consultation seule — les champs sont verrouillés"}</p></div>{!isEditing && canEditClient && <Button type="button" onClick={() => setIsEditing(true)}>Modifier</Button>}</div>}
      <fieldset disabled={!isEditing} className="space-y-3 min-w-0">
      <Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">{publicMode ? "Contact du commercial" : "Commercial"}</CardTitle></CardHeader>
        <CardContent className="px-4 pb-3 pt-0">
          {publicMode ? <div className="space-y-1"><Label className="text-xs">Téléphone du commercial qui vous accompagne *</Label><Input required type="tel" value={commercialPhone} onChange={e=>setCommercialPhone(e.target.value)} placeholder="225070000000" /></div> :
            <CommercialCombobox value={form.commercial_id || null} onChange={(value) => setField("commercial_id", value)} disabled={isEditing && (lockCommercialAssignment || client?.validation_statut === "modification_demandee")} placeholder="Rechercher ou sélectionner un commercial" />}
        </CardContent>
      </Card>

      <div className="rounded-lg border bg-muted/30 p-2 flex flex-wrap items-center justify-between gap-2">
        <div><p className="text-xs text-muted-foreground">Dossier</p><p className="font-mono font-semibold">{client?.id_unique || "—"}</p></div>
        <div className="flex flex-wrap gap-2">
          <Badge variant="outline">{isBeneficiary ? "Bénéficiaire particulier" : "Client officiel"}</Badge>
          {offer?.nom && <Badge>{offer.nom}</Badge>}

        </div>
      </div>

      {!isBeneficiary && (
      <Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Type de client</CardTitle></CardHeader>
        <CardContent className="px-4 pb-3 pt-0">
          <Select value={typePersonne} onValueChange={v=>setForm((x:any)=>({...x,type_personne:v,
            // Aucun mélange entre types : les champs de l'autre type sont vidés.
            ...(v==="personne_physique"
              ? {denomination_sociale:"",nature_organisation_code:"",forme_juridique_code:"",numero_enregistrement:"",nombre_membres:null,has_representant:false,has_cotitulaire:false,representant_type:""}
              : {nom:"",prenoms:"",nom_complet:"",civilite:"",statut_marital:"",date_naissance:"",lieu_naissance:"",has_representant:true,has_cotitulaire:true,
                 representant_type:v==="personne_morale"?"representant_legal":"representant_principal",
                 ...(v==="personne_morale"?{nombre_membres:null}:{forme_juridique_code:"",numero_enregistrement:""})})}))}>
            <SelectTrigger className="h-8"><SelectValue placeholder="Type de client"/></SelectTrigger>
            <SelectContent>{(refs("type_personne") as any[]).map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent>
          </Select>
        </CardContent>
      </Card>)}
      {isOrganisation && (
      <Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Identité de l’organisation</CardTitle></CardHeader>
        <CardContent className="space-y-2 px-4 pb-3 pt-0">
          <div className="min-w-0"><Label className="text-xs">Dénomination sociale *</Label><Input className="h-8" value={form.denomination_sociale||""} onChange={e=>{const v=e.target.value.trimStart();setForm((x:any)=>({...x,denomination_sociale:v,nom:v.toLocaleUpperCase("fr-FR"),nom_complet:v.toLocaleUpperCase("fr-FR")}));}} placeholder="Nom officiel"/></div>
          <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
            <div className="min-w-0"><Label className="text-xs">Nature *</Label><Select value={form.nature_organisation_code||""} onValueChange={v=>setField("nature_organisation_code",v)}><SelectTrigger className="h-8"><SelectValue placeholder="Sélectionner"/></SelectTrigger><SelectContent>{(refs("nature_organisation") as any[]).filter((r:any)=>r.code!=="communaute").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select></div>
            <div className="min-w-0"><Label className="text-xs">Forme juridique</Label><Select value={form.forme_juridique_code||""} onValueChange={v=>setField("forme_juridique_code",v)}><SelectTrigger className="h-8"><SelectValue placeholder="Sélectionner"/></SelectTrigger><SelectContent>{[["SARL","SARL"],["SAS","SAS"],["Association","Association"],["Fondation","Fondation"],["Religieuse","Communauté religieuse"],["Groupement","Groupement"],["Autre","Autre"]].map(([v,l])=><SelectItem key={v} value={v}>{l}</SelectItem>)}</SelectContent></Select></div>
            <div className="min-w-0"><Label className="text-xs">RCCM / numéro d’enregistrement</Label><Input className="h-8" value={form.numero_enregistrement||""} onChange={e=>setField("numero_enregistrement",e.target.value)}/></div>
          </div>
        </CardContent>
      </Card>)}
      {isFamily && (
      <Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Famille ou groupement informel</CardTitle></CardHeader>
        <CardContent className="space-y-2 px-4 pb-3 pt-0">
          <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
            <div className="min-w-0 sm:col-span-2"><Label className="text-xs">Nom du groupe ou de la famille *</Label><Input className="h-8" value={form.denomination_sociale||""} onChange={e=>{const v=e.target.value.trimStart();setForm((x:any)=>({...x,denomination_sociale:v,nom:v.toLocaleUpperCase("fr-FR"),nom_complet:v.toLocaleUpperCase("fr-FR")}));}}/></div>
            <div className="min-w-0"><Label className="text-xs">Nombre de membres</Label><Input className="h-8" type="number" min="2" value={form.nombre_membres??""} onChange={e=>setField("nombre_membres",e.target.value?Number(e.target.value):null)}/></div>
          </div>
          <div className="min-w-0"><Label className="text-xs">Nature du groupement</Label><Select value={form.nature_organisation_code||""} onValueChange={v=>setField("nature_organisation_code",v)}><SelectTrigger className="h-8"><SelectValue placeholder="Sélectionner"/></SelectTrigger><SelectContent>{(refs("nature_organisation") as any[]).filter((r:any)=>["communaute","autre"].includes(r.code)).map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select></div>
        </CardContent>
      </Card>)}
      {isPhysical && <Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Identité</CardTitle></CardHeader>
        <CardContent className="space-y-2 px-4 pb-3 pt-0">
          <div className="grid min-w-0 grid-cols-1 gap-2 lg:grid-cols-[minmax(76px,.65fr)_minmax(0,1.25fr)_minmax(0,1.25fr)_minmax(0,1fr)]">
            <div className="min-w-0"><Label className="text-xs">Civilité</Label><Select value={form.civilite || ""} onValueChange={v=>setField("civilite",v)}><SelectTrigger className="h-8"><SelectValue placeholder="Choisir"/></SelectTrigger><SelectContent>{refs("civilite").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select></div>
            <div className="min-w-0"><Label className="text-xs">Nom</Label><Input className="h-8" value={form.nom || ""} onChange={e=>{setField("nom",e.target.value);setField("nom_complet",[e.target.value,form.prenoms].filter(Boolean).join(" "));}}/></div>
            <div className="min-w-0"><Label className="text-xs">Prénom</Label><Input className="h-8" value={form.prenoms || ""} onChange={e=>{setField("prenoms",e.target.value);setField("nom_complet",[form.nom,e.target.value].filter(Boolean).join(" "));}}/></div>
            <div className="min-w-0"><Label className="text-xs">Situation matrimoniale</Label><Select value={form.statut_marital || ""} onValueChange={v=>setField("statut_marital",v)}><SelectTrigger className="h-8"><SelectValue placeholder="Choisir"/></SelectTrigger><SelectContent>{refs("statut_marital").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}<SelectItem value="concubinage">Concubinage</SelectItem></SelectContent></Select></div>
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2">
            <div className="min-w-0"><Label className="text-xs">Naissance</Label><Input className="h-8" type="date" value={form.date_naissance || ""} onChange={e=>setField("date_naissance",e.target.value)}/></div>
            <div className="min-w-0"><Label className="text-xs">Lieu de naissance</Label><Input className="h-8" value={form.lieu_naissance || ""} onChange={e=>setField("lieu_naissance",e.target.value)}/></div>
            <div className="min-w-0"><CountryNationalitySelect value={form.nationalite} onChange={v=>setField("nationalite",v)} compact /></div>
          </div>
        </CardContent>
      </Card>}

      <Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Coordonnées et résidence</CardTitle></CardHeader>
        <CardContent className="space-y-2 px-4 pb-3 pt-0">
          <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
          <div className="flex min-w-0 items-end gap-1.5">
            <div className="min-w-0 flex-1"><CountryPhoneInput compact label="Téléphone principal" required countryCode={form.telephone_indicatif || undefined} localValue={form.telephone_local || form.telephone || ""} onChange={v=>{setField("telephone_indicatif",v.callingCode);setField("telephone_local",v.localValue);setField("telephone",v.internationalValue)}}/></div>
            <label className="mb-0.5 flex h-[52px] w-[48px] shrink-0 flex-col items-center justify-between text-[9px] leading-3 text-muted-foreground"><span>WhatsApp</span><Checkbox className="h-3.5 w-3.5" checked={!!form.telephone_principal_whatsapp} onCheckedChange={v=>setField("telephone_principal_whatsapp",v===true)} /></label>
          </div>
          <div className="flex min-w-0 items-end gap-1.5">
            <div className="min-w-0 flex-1"><CountryPhoneInput compact label="Téléphone secondaire" countryCode={form.telephone_secondaire_indicatif || undefined} localValue={form.telephone_secondaire_local || form.telephone_secondaire || ""} onChange={v=>{setField("telephone_secondaire_indicatif",v.callingCode);setField("telephone_secondaire_local",v.localValue);setField("telephone_secondaire",v.internationalValue)}}/></div>
            <label className="mb-0.5 flex h-[52px] w-[48px] shrink-0 flex-col items-center justify-between text-[9px] leading-3 text-muted-foreground"><span>WhatsApp</span><Checkbox className="h-3.5 w-3.5" checked={!!form.telephone_secondaire_whatsapp} onCheckedChange={v=>setField("telephone_secondaire_whatsapp",v===true)} /></label>
          </div>
          </div>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-2">
          <div className="min-w-0"><Label className="text-xs">Email</Label><Input className="h-8" type="email" value={form.email || ""} onChange={e=>setField("email",e.target.value)}/></div>
          <GeographieCascade className="grid grid-cols-1 gap-2" districtId={form.district_id} regionId={form.region_id} showRegion={false} showDepartement={false} showSousPrefecture={false} showVillage={false} required onChange={(g)=>setForm((x:any)=>({...x,district_id:g.districtId||null,region_id:g.regionId||null,departement_id:null,sous_prefecture_id:null,village_id:null}))}/>
          <div className="min-w-0"><Label className="text-xs">Adresse complète</Label><Input className="h-8" value={form.domicile_residence || form.domicile || ""} onChange={e=>{setField("domicile_residence",e.target.value);setField("domicile",e.target.value);}} /></div>
          </div>
          <GeographieCascade className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-2" showDistrict={false} districtId={form.district_id} regionId={form.region_id} departementId={form.departement_id} sousPrefectureId={form.sous_prefecture_id} villageId={form.village_id} required onChange={(g)=>setForm((x:any)=>({...x,district_id:g.districtId||x.district_id||null,region_id:g.regionId||null,departement_id:g.departementId||null,sous_prefecture_id:g.sousPrefectureId||null,village_id:g.villageId||null,...(Object.prototype.hasOwnProperty.call(g,"villageName")?{localite:g.villageName??x.localite??""}:{})}))}/>
          <div className="md:col-span-2 rounded-md border p-3 space-y-2">
            <p className="text-xs font-semibold">Coordonnées GPS du site client</p>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
              <div><Label className="text-xs">Latitude</Label><Input className="h-8" type="number" step="any" value={form.latitude ?? ""} onChange={e=>setField("latitude",e.target.value === "" ? null : Number(e.target.value))} placeholder="Ex. -6.2107333" /></div>
              <div><Label className="text-xs">Longitude</Label><Input className="h-8" type="number" step="any" value={form.longitude ?? ""} onChange={e=>setField("longitude",e.target.value === "" ? null : Number(e.target.value))} placeholder="Ex. 6.925555" /></div>
            </div>
            <p className="text-[11px] text-muted-foreground">Coordonnées utilisées sur la carte et dans l’espace client.</p>
          </div>
        </CardContent>
      </Card>

      {isPhysical && <Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Pièce d’identité</CardTitle></CardHeader>
        <CardContent className="grid grid-cols-1 gap-2 px-4 pb-3 pt-0 sm:grid-cols-2 lg:grid-cols-3">
          <div className="min-w-0"><Label className="text-xs">Type de pièce</Label><PieceTypeSelect compact value={form.type_piece||""} onChange={v=>setField("type_piece",v)}/></div>
          <div className="min-w-0"><Label className="text-xs">Numéro de pièce</Label><Input className="h-8" value={form.numero_piece || ""} onChange={e=>setField("numero_piece",e.target.value)}/></div>
          <div className="min-w-0"><Label className="text-xs">Date de délivrance</Label><Input className="h-8" type="date" value={form.date_delivrance_piece || ""} onChange={e=>setField("date_delivrance_piece",e.target.value)}/></div>
        </CardContent>
      </Card>}
      {!isBeneficiary && (
        <div className="space-y-3"><EtapeRepresentantDynamique formData={form} updateFormData={updateRep}/></div>
      )}

      {!publicMode && (<Card className="overflow-hidden"><CardHeader className="px-4 py-2"><CardTitle className="text-sm">Client référent</CardTitle></CardHeader><CardContent className="space-y-3 px-4 pb-3 pt-0">
<label className="flex items-center gap-2 text-sm"><Checkbox checked={hasReferrer} onCheckedChange={v=>setHasReferrer(v===true)}/> Client recommandé par un client AgriCapital</label>
{hasReferrer && <div className="grid grid-cols-1 gap-2 sm:grid-cols-3"><div><Label className="text-xs">Nom du référent</Label><Input value={referrerName} onChange={e=>{setReferrerName(e.target.value);setReferrerClientId(null);}} onBlur={() => void searchReferrers().catch(error => toast({variant:"destructive",title:"Recherche impossible",description:getSafeErrorMessage(error)}))}/></div><div><Label className="text-xs">Téléphone</Label><Input value={referrerPhone} onChange={e=>{setReferrerPhone(e.target.value);setReferrerClientId(null);}} onBlur={() => void searchReferrers().catch(error => toast({variant:"destructive",title:"Recherche impossible",description:getSafeErrorMessage(error)}))}/></div><div><Label className="text-xs">Identifiant / N° contrat</Label><Input value={referrerIdentifier} onChange={e=>{setReferrerIdentifier(e.target.value);setReferrerClientId(null);}} onBlur={() => void searchReferrers().catch(error => toast({variant:"destructive",title:"Recherche impossible",description:getSafeErrorMessage(error)}))}/></div></div>}

{referrerMatches.length > 1 && <div className="rounded-md border p-2 space-y-1">{referrerMatches.map((match:any)=><button type="button" key={match.id} className="block w-full rounded px-2 py-1 text-left text-sm hover:bg-muted" onMouseDown={event=>event.preventDefault()} onClick={()=>selectReferrer(match)}>{match.nom_complet || "Client"} · {match.telephone || "—"} · {match.id_unique || match.numero_contrat || "—"}</button>)}</div>}
</CardContent></Card>)}{!createMode && (<Card className="overflow-hidden">
        <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Offre et parcours</CardTitle></CardHeader>
        <CardContent className="space-y-2 px-4 pb-3 pt-0">
          <div className="grid md:grid-cols-3 gap-2">
            <div><Label className="text-xs">Type de dossier</Label><Input className="h-8" value={isBeneficiary ? "Bénéficiaire particulier" : "Client officiel"} disabled /></div>
            <div>
              <Label className="text-xs">Offre enregistrée</Label>
              <Input className="h-8" value={offer?.nom || "Offre personnalisée"} disabled readOnly />
              <p className="mt-1 text-[10px] text-muted-foreground">L’offre d’origine est conservée. Seules la formule et la superficie peuvent être modifiées.</p>
            </div>
            <div>
              <Label className="text-xs">Formule contractuelle</Label>
              {availableFormulas.length > 1 ? (
                <Select value={currentFormulaCode} onValueChange={(code) => {
                  const nextFormula = availableFormulas.find((item: any) => item?.code === code);
                  if (!nextFormula) return;
                  setField("formule_code", code);
                  setField("formule_nom", nextFormula.nom || code);
                }}>
                  <SelectTrigger className="h-8"><SelectValue placeholder="Choisir une formule" /></SelectTrigger>
                  <SelectContent>{availableFormulas.map((item: any) => <SelectItem key={item.code} value={item.code}>{item.nom || item.code}</SelectItem>)}</SelectContent>
                </Select>
              ) : <Input className="h-8" value={selectedFormula?.nom || form.formule_nom || form.formule_code || "Personnalisée"} disabled readOnly />}
            </div>
          </div>
          {!isBeneficiary && offer && (
            <div className="grid grid-cols-1 gap-2 rounded-lg border bg-background p-3 sm:grid-cols-[minmax(150px,0.8fr)_1.2fr]">
              <div className="space-y-1">
                <Label className="text-xs">Superficie contractuelle (ha)</Label>
                <Input className="h-9" type="number" min="0.01" step="0.01"
                  value={form.total_hectares ?? form.superficie_ha ?? hectares}
                  onChange={(e) => {
                    const value = e.target.value === "" ? "" : Number(e.target.value);
                    setField("total_hectares", value);
                    setField("superficie_ha", value);
                  }} />
              </div>
              <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
                <div><p className="text-xs text-muted-foreground">Total du contrat</p><p className="text-sm font-semibold tabular-nums">{formatContractAmount(recalculatedTotal)}</p></div>
                <div><p className="text-xs text-muted-foreground">Paiement initial</p><p className="text-sm font-semibold tabular-nums">{formatContractAmount(recalculatedInitial)}</p></div>
                <div><p className="text-xs text-muted-foreground">Mensualité totale pour {hectares.toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha</p><p className="text-sm font-semibold tabular-nums">{formatContractAmount(recalculatedMonthly)}</p></div>
              </div>
            </div>
          )}
        </CardContent>
      </Card>)}

      <Card className="overflow-hidden">
        {publicMode && <Card className="overflow-hidden"><CardHeader className="px-4 py-2"><CardTitle className="text-sm">Recommandation</CardTitle></CardHeader><CardContent className="space-y-2 px-4 pb-3 pt-0"><div className="flex items-center gap-2"><Checkbox id="client-referrer" checked={hasReferrer} onCheckedChange={(value)=>setHasReferrer(value===true)}/><Label htmlFor="client-referrer" className="text-sm">Un client AgriCapital vous a recommandé</Label></div>{hasReferrer && <div className="grid grid-cols-1 gap-2 sm:grid-cols-3"><div><Label className="text-xs">Nom du client référent</Label><Input value={referrerName} onChange={e=>{setReferrerName(e.target.value);setReferrerClientId(null);}} placeholder="Nom et prénoms"/></div><div><Label className="text-xs">Téléphone</Label><Input value={referrerPhone} onChange={e=>{setReferrerPhone(e.target.value);setReferrerClientId(null);}} placeholder="Numéro du client"/></div><div><Label className="text-xs">Identifiant client / contrat</Label><Input value={referrerIdentifier} onChange={e=>{setReferrerIdentifier(e.target.value);setReferrerClientId(null);}} placeholder="Identifiant connu"/></div></div>}<p className="text-xs text-muted-foreground">Le rapprochement avec un dossier client existant sera vérifié avant toute attribution d’avantage.</p></CardContent></Card>}
      <CardHeader className="px-4 py-2"><CardTitle className="text-sm">Identité, photos du client et contrat</CardTitle></CardHeader>
        <CardContent className="grid min-w-0 grid-cols-1 gap-2 px-3 pb-3 pt-0 sm:grid-cols-4 sm:gap-3">
          <div className="min-w-0"><Label className="text-xs">Recto</Label>{fileUpload("Recto","piece_recto",pieceRectoFile,form.fichier_piece_recto_url,pieceRectoPreview,setPieceRectoFile,setPieceRectoPreview,true)}</div>
          <div className="min-w-0"><Label className="text-xs">Verso</Label>{fileUpload("Verso","piece_verso",pieceVersoFile,form.fichier_piece_verso_url,pieceVersoPreview,setPieceVersoFile,setPieceVersoPreview,false)}</div>
          <div className="min-w-0">{fileUpload("Photo","photo_profil",photoFile,form.photo_profil_url,photoPreview,setPhotoFile,setPhotoPreview)}</div>
          <div className="min-w-0 space-y-1">
            <Label className="text-xs">Contrat</Label>
            {contractDocument && !contractFile && <p className="text-[11px] text-muted-foreground">Contrat déjà joint.</p>}
            <FileUploadVisual
              label="Contrat signé"
              field="fiche_contrat"
              accept="application/pdf,image/*"
              currentFile={contractFile}
              currentPreview={contractPreview}
              existingPreview={storedContractPreview}
              onFileChange={(_, file, preview) => { setContractFile(file); setContractPreview(preview); }}
              compact
            />
          </div>
        </CardContent>
      </Card>

      </fieldset>
      <div className="flex justify-end gap-3 sticky bottom-0 bg-background py-2 border-t">
        <Button type="button" variant="secondary" onClick={() => { if (readOnly) { setForm({ ...(client || {}) }); setIsEditing(false); setPhotoFile(null); setPieceRectoFile(null); setPieceVersoFile(null); } else onCancel(); }}>{isEditing ? "Annuler" : "Retour"}</Button>
        {(publicMode || (isEditing && canEditClient)) && <Button type="button" onClick={() => void onSubmit(false)} disabled={loading}>{loading ? "Enregistrement..." : publicMode ? "Soumettre ma demande" : createMode ? "Créer le client" : "Enregistrer les modifications"}</Button>}
      </div>
      <Dialog open={!!overpayment} onOpenChange={() => undefined}>
        <DialogContent onEscapeKeyDown={(event) => event.preventDefault()} onPointerDownOutside={(event) => event.preventDefault()} onInteractOutside={(event) => event.preventDefault()}>
          <DialogHeader>
            <DialogTitle>Avertissement de trop-perçu sur le contrat</DialogTitle>
            <DialogDescription>
              Le client a déjà versé {Number(overpayment?.paid || 0).toLocaleString("fr-FR")} FCFA, alors que le nouveau contrat recalculé pour cette superficie est de {Number(overpayment?.total || 0).toLocaleString("fr-FR")} FCFA.
              Un excédent de {Number(overpayment?.credit || 0).toLocaleString("fr-FR")} FCFA sera constaté sur la fiche du client et enregistré comme avoir pour de futurs rachats de parcelles.
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => {
              const restored = Number(overpayment?.previousSurface || client?.total_hectares || client?.superficie_ha || originalSurface);
              setField("total_hectares", restored);
              setField("superficie_ha", restored);
              setOverpayment(null);
            }}>Annuler</Button>
            <Button type="button" disabled={loading} onClick={() => { setOverpayment(null); void onSubmit(true); }}>
              {loading ? "Enregistrement..." : "Continuer"}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default ClientForm;
