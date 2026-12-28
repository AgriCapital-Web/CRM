import { useCallback, useEffect, useMemo, useState } from "react";
import { useSearchParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import TableSearchInput from "@/components/common/TableSearchInput";
import SignaturePad from "@/components/common/SignaturePad";
import { QRCodeSVG } from "qrcode.react";
import { FileCheck2, FileUp, RefreshCw, ShieldCheck, Send, CheckCircle2, XCircle, ExternalLink, Share2, Copy, FilePlus } from "lucide-react";
import { toast } from "sonner";

type ContractRecord = {
  id: string;
  reference: string;
  contract_type: string;
  intake_mode: "online" | "paper_scan";
  status: string;
  owner_auth_user_id: string | null;
  client_id: string | null;
  subject_name: string | null;
  subject_email: string | null;
  subject_phone: string | null;
  identity_type?: string | null;
  identity_number?: string | null;
  identity_portrait_path?: string | null;
  identity_front_path?: string | null;
  identity_back_path?: string | null;
  template_key: string | null;
  template_version: string | null;
  generated_document_path: string | null;
  validated_document_path: string | null;
  signature_path?: string | null;
  source_scan_paths?: string[] | null;
  verification_code?: string | null;
  submitted_at: string | null;
  approved_at: string | null;
  created_at: string;
};
type ClientOption = { id: string; nom_complet: string | null; id_unique: string | null };
type TemplateRecord = { id: string; template_key: string; version: string; label: string; source_file_name: string; is_active: boolean };

const CONTRACT_TYPES = [
  { value: "convention_mise_en_valeur", label: "Convention de mise en valeur" },
  { value: "palm_invest", label: "Acquisition PalmInvest" },
  { value: "terra_palm", label: "Acquisition TerraPalm" },
  { value: "palm_terroir", label: "PalmTerroir" },
  { value: "prestataire_commercial", label: "Prestation — Commercial" },
  { value: "prestataire_technicien", label: "Prestation — Technicien" },
  { value: "prestataire_mobilisation_fonciere", label: "Prestation — Mobilisateur foncier" },
  { value: "autre", label: "Attestation / procuration" },
];
const TEMPLATE_OPTIONS = [
  { value: "convention_mise_en_valeur", label: "Convention de mise en valeur" },
  { value: "acquisition_personne_physique", label: "Acquisition — personne physique" },
  { value: "acquisition_personne_morale", label: "Acquisition — personne morale" },
  { value: "palmterroir", label: "PalmTerroir" },
  { value: "prestation_commerciale", label: "Prestation commerciale" },
  { value: "prestation_technique", label: "Prestation technique" },
  { value: "prestation_mobilisation_fonciere", label: "Prestation de mobilisation foncière" },
  { value: "attestation_propriete", label: "Attestation de propriété / droit foncier" },
  { value: "procuration", label: "Procuration" },
];
const STATUS_LABEL: Record<string, string> = {
  draft: "Brouillon", submitted: "Soumis", in_review: "En validation",
  approved: "Approuvé", rejected: "Refusé", cancelled: "Annulé", archived: "Archivé",
};
const TYPE_LABEL = Object.fromEntries(CONTRACT_TYPES.map(item => [item.value, item.label]));
const safeFileName = (name: string) => name.normalize("NFKD").replace(/[^a-zA-Z0-9._-]+/g, "-").replace(/-+/g, "-").slice(-120) || "document";

export default function Contracts() {
  const [searchParams] = useSearchParams();
  const requestedContractId = searchParams.get("contractId");
  const { user } = useAuth();
  const { can } = usePermissions();
  const canView = can("documents.view") || can("foncier.view") || can("clients.view") || can("parametres.manage_users");
  const canManage = can("documents.upload") || can("foncier.manage_conventions") || can("parametres.manage_users");
  const canManageFoncier = can("foncier.manage_conventions");
  const canReview = can("documents.validate") || can("clients.validate") || can("foncier.validate_documents") || can("parametres.manage_users");
  const [records, setRecords] = useState<ContractRecord[]>([]);
  const [clients, setClients] = useState<ClientOption[]>([]);
  const [templates, setTemplates] = useState<TemplateRecord[]>([]);
  const [templateUploadOpen, setTemplateUploadOpen] = useState(false);
  const [newTemplateKey, setNewTemplateKey] = useState("convention_mise_en_valeur");
  const [newTemplateLabel, setNewTemplateLabel] = useState("Convention de mise en valeur");
  const [newTemplateVersion, setNewTemplateVersion] = useState("1");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [search, setSearch] = useState("");
  const [statusFilter, setStatusFilter] = useState("all");
  const [createOpen, setCreateOpen] = useState(false);
  const [selected, setSelected] = useState<ContractRecord | null>(null);
  const [detailOpen, setDetailOpen] = useState(false);
  const [reviewComment, setReviewComment] = useState("");
  const [shareOpen, setShareOpen] = useState(false);
  const [shareEmail, setShareEmail] = useState("");
  const [shareExpires, setShareExpires] = useState("7");
  const [shareResult, setShareResult] = useState<{ share_id: string; share_url: string; otp_delivery: "email"; otp_recipient: string; otp_expires_at: string; expires_at: string } | null>(null);
  const [shares, setShares] = useState<any[]>([]);
  const [contractType, setContractType] = useState("convention_mise_en_valeur");
  const [intakeMode, setIntakeMode] = useState<"online" | "paper_scan">("online");
  const [templateKey, setTemplateKey] = useState("convention_mise_en_valeur");
  const [templateVersion, setTemplateVersion] = useState("1");
  const [subjectName, setSubjectName] = useState("");
  const [subjectEmail, setSubjectEmail] = useState("");
  const [subjectPhone, setSubjectPhone] = useState("");
  const [identityType, setIdentityType] = useState("cni");
  const [identityNumber, setIdentityNumber] = useState("");
  const [legalPersonType, setLegalPersonType] = useState<"personne_physique" | "personne_morale" | "famille_informelle">("personne_physique");
  const [clientId, setClientId] = useState("none");
  const [ownerId, setOwnerId] = useState("none");
  const [owners, setOwners] = useState<any[]>([]);
  const [ownerConventions, setOwnerConventions] = useState<any[]>([]);
  const [ownerParcels, setOwnerParcels] = useState<any[]>([]);
  const [autoRouteFromClient, setAutoRouteFromClient] = useState(true);
  const [preparationNote, setPreparationNote] = useState("");
  const [signatureDraft, setSignatureDraft] = useState<string | null>(null);
  const [clientCanSign, setClientCanSign] = useState(false);

  const load = useCallback(async () => {
    if (!canView) { setLoading(false); return; }
    setLoading(true);
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: { action: "list" } });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      const loadedRecords = (data?.records || []) as ContractRecord[];
      setRecords(loadedRecords);
      if (requestedContractId) {
        const requestedRecord = loadedRecords.find(record => record.id === requestedContractId);
        if (requestedRecord) { setSelected(requestedRecord); setDetailOpen(true); }
      }
      let templateResult = await supabase.functions.invoke("contract-workflow", { body: { action: "list_templates" } });
      if (templateResult.error) throw templateResult.error;
      if (templateResult.data?.error) throw new Error(templateResult.data.error);
      let activeTemplates = (templateResult.data?.templates || []) as TemplateRecord[];
      const officialKitKeys = ["acquisition_personne_physique", "acquisition_personne_morale", "palmterroir", "convention_mise_en_valeur", "procuration", "prestation_commerciale", "prestation_technique", "prestation_mobilisation_fonciere"];
      const OFFICIAL_KIT_VERSION = "3";
      const officialKitIncomplete = officialKitKeys.some(key => !activeTemplates.some(item => item.template_key === key && item.is_active && String(item.version) === OFFICIAL_KIT_VERSION));
      if (officialKitIncomplete && canManage) {
        const seedResult = await supabase.functions.invoke("contract-template-seed", { body: { action: "seed" } });
        if (!seedResult.error && !seedResult.data?.error) {
          templateResult = await supabase.functions.invoke("contract-workflow", { body: { action: "list_templates" } });
          if (!templateResult.error && !templateResult.data?.error) activeTemplates = (templateResult.data?.templates || []) as TemplateRecord[];
        } else {
          toast.error("Import automatique des modèles officiels impossible : " + (seedResult.data?.error || seedResult.error?.message || "vérifiez les droits de gestion."));
        }
      }
      setTemplates(activeTemplates);
    } catch (error: any) {
      toast.error("Chargement des dossiers contractuels impossible : " + (error?.message || "erreur inconnue"));
    } finally { setLoading(false); }
  }, [canView, canManage, requestedContractId]);

  useEffect(() => { void load(); }, [load]);
  useEffect(() => {
    let active = true;
    setClientCanSign(false);
    if (!selected?.client_id || !user?.id) return () => { active = false; };
    void (supabase as any).rpc("crm_is_current_user_contract_client", { p_contract_id: selected.id })
      .then(({ data, error }) => { if (active && !error) setClientCanSign(data === true); });
    return () => { active = false; };
  }, [selected?.client_id, user?.id]);
  useEffect(() => {
    if (!canManage) return;
    let active = true;
    void (supabase as any).from("clients").select("id,nom_complet,id_unique").order("nom_complet").limit(500)
      .then(({ data, error }: any) => { if (active && !error) setClients(data || []); });
    if (canManageFoncier) {
      Promise.all([
        (supabase as any).from("proprietaires_terres").select("*, districts(nom), regions(nom), departements(nom), sous_prefectures(nom)").order("created_at",{ascending:false}).limit(500),
        (supabase as any).from("conventions_foncieres").select("*").order("created_at",{ascending:false}).limit(1000),
        (supabase as any).from("parcelles").select("*").order("created_at",{ascending:false}).limit(1000),
      ]).then(([ownerResult,conventionResult,parcelResult]:any[])=>{
        if(!active)return;
        if(!ownerResult.error)setOwners(ownerResult.data||[]);
        if(!conventionResult.error)setOwnerConventions(conventionResult.data||[]);
        if(!parcelResult.error)setOwnerParcels(parcelResult.data||[]);
      }).catch((error:any)=>console.warn("[Contrats] Chargement des dossiers fonciers indisponible",error));
    }
    return () => { active = false; };
  }, [canManage, canManageFoncier]);

  const allowedTemplateKeys = contractType === "palm_invest" || contractType === "terra_palm" ? [(["personne_morale", "famille_informelle"].includes(legalPersonType) ? "acquisition_personne_morale" : "acquisition_personne_physique")] : contractType === "palm_terroir" ? ["palmterroir"] : contractType === "prestataire_commercial" ? ["prestation_commerciale"] : contractType === "prestataire_technicien" ? ["prestation_technique"] : contractType === "prestataire_mobilisation_fonciere" ? ["prestation_mobilisation_fonciere"] : contractType === "autre" ? ["attestation_propriete", "procuration"] : ["convention_mise_en_valeur"];
  const availableTemplates = templates.filter(template => allowedTemplateKeys.includes(template.template_key));
  const filtered = useMemo(() => records.filter(record =>
    (statusFilter === "all" || record.status === statusFilter) &&
    [record.reference, record.subject_name, record.subject_email, TYPE_LABEL[record.contract_type] || record.contract_type]
      .join(" ").toLocaleLowerCase("fr-FR").includes(search.trim().toLocaleLowerCase("fr-FR"))
  ), [records, search, statusFilter]);

  const resetForm = () => {
    setContractType("convention_mise_en_valeur");
    setIntakeMode("online");
    const defaultTemplate = templates.find(item => item.template_key === "convention_mise_en_valeur");
    setTemplateKey(defaultTemplate?.template_key || "");
    setTemplateVersion(defaultTemplate?.version || "");
    setSubjectName("");
    setSubjectEmail("");
    setSubjectPhone("");
    setIdentityType("cni");
    setIdentityNumber("");
    setLegalPersonType("personne_physique");
    setClientId("none");
    setOwnerId("none");
    setAutoRouteFromClient(true);
    setPreparationNote("");
    setSignatureDraft(null);
  };

  const createDraft = async () => {
    const linkedClient = clientId !== "none";
    const linkedOwner = contractType === "convention_mise_en_valeur" && ownerId !== "none";
    const owner = linkedOwner ? owners.find(item => item.id === ownerId) : null;
    const ownerConvention = owner ? ownerConventions.find(item => item.proprietaire_id === owner.id && item.type_convention === "plante_partage" && item.statut !== "annulee") : null;
    const ownerParcel = owner ? (ownerParcels.find(item => item.id === ownerConvention?.parcelle_id) || ownerParcels.find(item => item.proprietaire_id === owner.id)) : null;
    const templateReady = availableTemplates.some(item => item.template_key === templateKey && item.version === templateVersion);
    if (!linkedClient && intakeMode === "online" && ["palm_invest", "terra_palm", "palm_terroir"].includes(contractType)) {
      toast.error("Pour générer un contrat d’acquisition ou d’accompagnement complet en ligne, sélectionnez une fiche client. Pour un nouveau client, utilisez le parcours Acquisition.");
      return;
    }
    if (!user?.id || (!subjectName.trim() && !linkedClient && !owner) || (!autoRouteFromClient && !templateReady)) {
      toast.error("Sélectionnez un client ou un propriétaire enregistré, ou renseignez le signataire et le modèle officiel.");
      return;
    }
    if (linkedOwner && !ownerConvention) {
      toast.error("Aucune convention foncière n’est associée à ce propriétaire. Enregistrez d’abord la parcelle et la convention.");
      return;
    }
    setSaving(true);
    try {
      const ownerName = owner ? (owner.type_proprietaire === "personne_morale" ? owner.denomination_sociale : owner.type_proprietaire === "famille_groupement" ? owner.nom_representant || owner.nom_complet : [owner.nom,owner.prenoms].filter(Boolean).join(" ").trim() || owner.nom_complet) : "";
      const ownerSnapshot = owner ? {
        ...owner,
        type_personne: owner.type_proprietaire === "personne_morale" ? "personne_morale" : "personne_physique",
        nom_complet: ownerName || owner.nom_complet,
        domicile_residence: owner.lieu_residence || "",
        region_nom: owner.regions?.nom || "",
        departement_nom: owner.departements?.nom || "",
        sous_prefecture_nom: owner.sous_prefectures?.nom || "",
        metadata: { ...(owner.metadata || {}), informations_foncieres: {
          ...(owner.metadata?.informations_foncieres || {}),
          localite: owner.localite || owner.village || "",
          reference_cadastrale: owner.reference_cadastrale || "",
          statut_foncier: owner.statut_foncier || "",
          type_convention: ownerConvention?.type_convention || "",
          date_signature: ownerConvention?.date_signature || owner.date_signature_convention || "",
          part_proprietaire_ha: ownerConvention?.part_proprietaire_ha ?? owner.part_proprietaire_ha,
          part_agricapital_ha: ownerConvention?.part_agricapital_ha ?? owner.part_agricapital_ha,
          caution_totale: ownerConvention?.caution_totale ?? owner.caution_totale,
          limites_nord: owner.limites_nord || "", limites_sud: owner.limites_sud || "",
          limites_est: owner.limites_est || "", limites_ouest: owner.limites_ouest || "",
          servitudes: owner.servitudes || "",
        }},
      } : null;
      const parcelSnapshot = owner ? {
        ...(ownerParcel || {}),
        surface_totale_ha: ownerConvention?.surface_totale_ha ?? owner.surface_totale_declaree_ha,
        surface_proprietaire_ha: ownerConvention?.part_proprietaire_ha ?? owner.part_proprietaire_ha,
        surface_agricapital_ha: ownerConvention?.part_agricapital_ha ?? owner.part_agricapital_ha,
        village: ownerParcel?.village || owner.village || owner.localite || "",
        region_nom: owner.regions?.nom || "", departement_nom: owner.departements?.nom || "",
        sous_prefecture_nom: owner.sous_prefectures?.nom || "",
        reference_convention: ownerConvention?.reference || owner.reference_cadastrale || "",
      } : null;
      const foncierSnapshot = owner ? {
        proprietaire_id: owner.id, convention_id: ownerConvention?.id, parcelle_id: ownerParcel?.id || null,
        type_convention: ownerConvention?.type_convention || "plante_partage",
        date_signature: ownerConvention?.date_signature || owner.date_signature_convention || "",
        surface_totale_ha: ownerConvention?.surface_totale_ha ?? owner.surface_totale_declaree_ha,
        surface_campagne_ha: ownerConvention?.surface_campagne_ha ?? owner.surface_campagne_ha,
        part_proprietaire_pct: ownerConvention?.part_proprietaire_pct ?? owner.part_proprietaire_pct,
        part_agricapital_pct: ownerConvention?.part_agricapital_pct ?? owner.part_agricapital_pct,
        part_proprietaire_ha: ownerConvention?.part_proprietaire_ha ?? owner.part_proprietaire_ha,
        part_agricapital_ha: ownerConvention?.part_agricapital_ha ?? owner.part_agricapital_ha,
        caution_par_ha: ownerConvention?.caution_par_ha ?? owner.caution_par_ha,
        caution_totale: ownerConvention?.caution_totale ?? owner.caution_totale,
        statut_foncier: owner.statut_foncier || "", reference_cadastrale: owner.reference_cadastrale || "",
        limites_nord: owner.limites_nord || "", limites_sud: owner.limites_sud || "",
        limites_est: owner.limites_est || "", limites_ouest: owner.limites_ouest || "", servitudes: owner.servitudes || "",
      } : null;
      const { data, error } = await supabase.functions.invoke("contract-workflow", {
        body: {
          action: "create", contract_type: contractType, intake_mode: intakeMode,
          client_id: linkedClient ? clientId : null,
          auto_route_from_client: linkedClient && autoRouteFromClient,
          subject_name: ownerName || subjectName.trim() || (linkedClient ? clients.find(client => client.id === clientId)?.nom_complet || null : null),
          subject_email: owner?.email || subjectEmail.trim() || null,
          subject_phone: owner?.telephone || subjectPhone.trim() || null,
          identity_type: owner?.type_piece || (linkedClient ? null : identityType || null),
          identity_number: owner?.numero_piece || (linkedClient ? null : identityNumber.trim() || null),
          identity_data: owner ? { owner_id: owner.id, owner_type: owner.type_proprietaire, owner_name: ownerName } : { declared_by_signer: true },
          template_key: templateKey, template_version: templateVersion.trim() || "1",
          contract_data: {
            preparation_note: preparationNote.trim(), prepared_from_crm: true,
            ...(owner ? { client_snapshot: ownerSnapshot, parcel_snapshot: parcelSnapshot, foncier_snapshot: foncierSnapshot, proprietaire_id: owner.id, convention_id: ownerConvention?.id } : {}),
            ...(["palm_invest", "terra_palm", "palm_terroir"].includes(contractType) ? { personne_type: legalPersonType } : {}),
            ...(contractType === "palm_terroir" ? { offre: "PalmTerroir" } : contractType === "palm_invest" ? { offre: "PalmInvest" } : contractType === "terra_palm" ? { offre: "TerraPalm" } : contractType === "convention_mise_en_valeur" ? { offre: "Convention de mise en valeur agricole" } : {}),
            ...(owner ? { acquisition_snapshot: { offre_nom: "Convention de mise en valeur agricole", offre_code: "convention_mise_en_valeur", famille_offre: "convention_fonciere", superficie_ha: ownerConvention?.surface_totale_ha ?? owner.surface_totale_declaree_ha } } : {}),
          },
        },
      });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      const generatedDocumentPath: string | null = null;
      setCreateOpen(false); resetForm(); await load();
      const created = {
        ...data.record, contract_type: data.record.contract_type || contractType, intake_mode: intakeMode,
        status: "draft", owner_auth_user_id: user.id, client_id: linkedClient ? clientId : null,
        subject_name: data.record.subject_name || ownerName || subjectName.trim(),
        subject_email: data.record.subject_email || owner?.email || subjectEmail.trim() || null,
        subject_phone: data.record.subject_phone || owner?.telephone || subjectPhone.trim() || null,
        identity_type: data.record.identity_type || owner?.type_piece || identityType,
        identity_number: data.record.identity_number || owner?.numero_piece || identityNumber.trim() || null,
        generated_document_path: generatedDocumentPath, validated_document_path: null,
        submitted_at: null, approved_at: null, created_at: data.record.created_at,
      } as ContractRecord;
      setSelected(created); setDetailOpen(true);
      if (generatedDocumentPath) toast.success("Contrat complet généré avec les informations du propriétaire, de la parcelle et de la convention.");
      else toast.success("Brouillon contractuel créé.");
    } catch (error: any) {
      toast.error("Création impossible : " + (error?.message || "erreur inconnue"));
    } finally { setSaving(false); }
  };

  const uploadFile = async (file: File, kind: "pdf" | "signature" | "identity_portrait" | "identity_front" | "identity_back") => {
    if (!selected || !user?.id) return;
    if (kind === "pdf" && file.type !== "application/pdf") { toast.error("Le document contractuel doit être un PDF."); return; }
    if (kind === "signature" && !["image/png", "image/jpeg", "image/webp"].includes(file.type)) { toast.error("La signature doit être une image PNG, JPEG ou WebP."); return; }
    if (kind.startsWith("identity_") && !(file.type.startsWith("image/") || file.type === "application/pdf")) { toast.error("La pièce doit être une image ou un PDF."); return; }
    if (kind.startsWith("identity_") && !(file.type.startsWith("image/") || file.type === "application/pdf")) { toast.error("La pièce doit être une image ou un PDF."); return; }
    if (file.size > 50 * 1024 * 1024) { toast.error("Fichier trop volumineux (50 Mo maximum)."); return; }
    setSaving(true);
    try {
      const path = user.id + "/" + selected.id + "/" + crypto.randomUUID() + "-" + safeFileName(file.name);
      const { error: uploadError } = await supabase.storage.from("contracts").upload(path, file, { contentType: file.type, upsert: false });
      if (uploadError) throw uploadError;
      const patch = kind === "pdf"
        ? { generated_document_path: path, ...(selected.intake_mode === "paper_scan" ? { source_scan_paths: [path] } : {}) }
        : kind === "signature" ? { signature_path: path, generated_document_path: null }
        : kind === "identity_portrait" ? { identity_portrait_path: path }
        : kind === "identity_front" ? { identity_front_path: path }
        : { identity_back_path: path };
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: { action: "update", id: selected.id, ...patch } });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      setSelected(current => current ? { ...current, ...patch } : current);
      await load();
      toast.success(kind === "pdf" ? "PDF contractuel ajouté." : "Signature ajoutée.");
    } catch (error: any) {
      toast.error("Envoi du fichier impossible : " + (error?.message || "erreur inconnue"));
    } finally { setSaving(false); }
  };

  const saveSignature = async () => {
    if (!signatureDraft || !selected || !clientCanSign) return;
    setSaving(true);
    try {
      const { data, error } = await supabase.functions.invoke("generate-contract", {
        body: { action: "sign", contractId: selected.id, accepted: true, signature_data_url: signatureDraft },
      });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      const primary = (data?.documents || []).find((item: any) => item.type !== "Fiche_Procuration");
      if (data?.pending) { setSignatureDraft(null); toast.info(data.message || "Des signatures complémentaires sont encore attendues."); await load(); return; }
      if (!primary?.path) throw new Error("Le PDF signé n'a pas été retourné.");
      setSelected(current => current ? { ...current, signature_path: "enregistrée", generated_document_path: primary.path } : current);
      setSignatureDraft(null);
      await load();
      toast.success("Signature du titulaire enregistrée et contrat officiel généré.");
    } catch (error: any) {
      toast.error("Signature impossible : " + (error?.message || "erreur inconnue"));
    } finally { setSaving(false); }
  };

  const generatePdf = async () => {
    if (!selected) return;
    setSaving(true);
    try {
      const { data, error } = await supabase.functions.invoke("generate-contract", { body: { contractId: selected.id, preview: true } });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      const preview = (data?.documents || []).find((item: any) => item.type !== "Fiche_Procuration");
      if (!preview?.path) throw new Error("L'aperçu du modèle officiel n'a pas été retourné.");
      const saved = await supabase.functions.invoke("contract-workflow", { body: { action: "update", id: selected.id, generated_document_path: preview.path } });
      if (saved.error) throw saved.error;
      if (saved.data?.error) throw new Error(saved.data.error);
      setSelected(current => current ? { ...current, generated_document_path: preview.path } : current);
      await load();
      toast.success("Contrat complet généré à partir du modèle officiel et des données contractuelles enregistrées.");
    } catch (error: any) {
      toast.error("Génération du PDF impossible : " + (error?.message || "erreur inconnue"));
    } finally { setSaving(false); }
  };

  const submit = async () => {
    if (!selected) return;
    setSaving(true);
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: { action: "submit", id: selected.id } });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      toast.success("Dossier transmis au circuit de validation.");
      setDetailOpen(false);
      setSelected(null);
      await load();
    } catch (error: any) {
      toast.error("Soumission impossible : " + (error?.message || "vérifiez le PDF et la signature."));
    } finally { setSaving(false); }
  };

  const review = async (decision: "approve" | "reject") => {
    if (!selected) return;
    if (decision === "reject" && !reviewComment.trim()) { toast.error("Le motif du refus est obligatoire."); return; }
    setSaving(true);
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", {
        body: { action: "review", id: selected.id, decision, comment: reviewComment.trim() },
      });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      toast.success(decision === "approve" ? "Visa enregistré." : "Dossier refusé.");
      setReviewComment("");
      setDetailOpen(false);
      setSelected(null);
      await load();
    } catch (error: any) {
      toast.error("Décision impossible : " + (error?.message || "permission ou étape invalide."));
    } finally { setSaving(false); }
  };

  const openPdf = async (record: ContractRecord) => {
    const field = record.validated_document_path ? "validated_document_path" : "generated_document_path";
    if (!record[field]) return;
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: { action: "signed_url", id: record.id, field, download: record.status === "approved" && Boolean(record.validated_document_path) } });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      if (!data?.url) throw new Error("Lien temporaire indisponible.");
      window.open(data.url, "_blank", "noopener,noreferrer");
    } catch (error: any) { toast.error("Ouverture impossible : " + (error?.message || "accès refusé")); }
  };

  const loadShares = useCallback(async (id: string) => {
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: { action: "list_shares", id } });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      setShares(data?.shares || []);
    } catch (error: any) { toast.error("Chargement des partages impossible : " + (error?.message || "accès refusé")); }
  }, []);

  const revokeShare = async (shareId: string) => {
    setSaving(true);
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: { action: "revoke_share", share_id: shareId } });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      if (selected) await loadShares(selected.id);
      toast.success("Lien de partage révoqué.");
    } catch (error: any) { toast.error("Révocation impossible : " + (error?.message || "erreur inconnue")); }
    finally { setSaving(false); }
  };

  const createShare = async () => {
    if (!selected || !shareEmail.trim()) { toast.error("Adresse e-mail du destinataire requise."); return; }
    setSaving(true);
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: {
        action: "create_share", id: selected.id, email: shareEmail.trim(), expires_days: Number(shareExpires),
      }});
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      setShareResult(data);
      await loadShares(selected.id);
      toast.success("Lien privé créé et code OTP envoyé par e-mail.");
    } catch (error: any) { toast.error("Partage impossible : " + (error?.message || "erreur inconnue")); }
    finally { setSaving(false); }
  };

  const copyValue = async (value: string) => {
    try { await navigator.clipboard.writeText(value); toast.success("Copié."); }
    catch { toast.error("Copie impossible sur cet appareil."); }
  };

  useEffect(() => { if (detailOpen && selected?.status === "approved") void loadShares(selected.id); else setShares([]); }, [detailOpen, selected?.id, selected?.status, loadShares]);

  const openTemplate = async (template: TemplateRecord) => {
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", {
        body: { action: "template_url", template_id: template.id },
      });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      if (!data?.url) throw new Error("Lien temporaire du modèle indisponible.");
      window.open(data.url, "_blank", "noopener,noreferrer");
    } catch (error: any) {
      toast.error("Ouverture du modèle impossible : " + (error?.message || "accès refusé"));
    }
  };

  const uploadTemplate = async (file: File) => {
    if (!user?.id || !canManage) return;
    if (file.type !== "application/pdf" || !file.name.toLowerCase().endsWith(".pdf")) {
      toast.error("Le modèle doit être un fichier PDF.");
      return;
    }
    if (file.size > 50 * 1024 * 1024) {
      toast.error("Le modèle dépasse la limite de 50 Mo.");
      return;
    }
    if (!newTemplateKey.trim() || !newTemplateVersion.trim() || !newTemplateLabel.trim()) {
      toast.error("Renseignez le type, le libellé et la version du modèle.");
      return;
    }
    setSaving(true);
    let uploadedPath: string | null = null;
    try {
      uploadedPath = user.id + "/templates/" + crypto.randomUUID() + "-" + safeFileName(file.name);
      const { error: uploadError } = await supabase.storage.from("contracts").upload(
        uploadedPath, file, { contentType: "application/pdf", upsert: false },
      );
      if (uploadError) throw uploadError;

      const { data, error } = await supabase.functions.invoke("contract-workflow", {
        body: {
          action: "register_template",
          template_key: newTemplateKey,
          version: newTemplateVersion.trim(),
          label: newTemplateLabel.trim(),
          storage_path: uploadedPath,
          source_file_name: file.name,
        },
      });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);

      setTemplateUploadOpen(false);
      toast.success("Modèle PDF officiel enregistré.");
      await load();
    } catch (error: any) {
      if (uploadedPath) {
        const { error: cleanupError } = await supabase.storage.from("contracts").remove([uploadedPath]);
        if (cleanupError) console.warn("[Contrats] Nettoyage du modèle incomplet", cleanupError);
      }
      toast.error("Enregistrement du modèle impossible : " + (error?.message || "erreur inconnue"));
    } finally {
      setSaving(false);
    }
  };

  const statusVariant = (status: string) => status === "approved" ? "default" : status === "rejected" ? "destructive" : "outline";

  const content = (
    <div className="mx-auto w-full max-w-7xl min-w-0 space-y-4 p-2 sm:p-4">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 items-center gap-2">
          <FileCheck2 className="h-6 w-6 text-primary"/>
          <div><h1 className="text-xl font-semibold sm:text-2xl">Contrats et documents</h1><p className="text-xs text-muted-foreground">Préparation, pièces contractuelles et circuit de validation.</p></div>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button type="button" variant="outline" onClick={() => void load()} disabled={loading}><RefreshCw className="mr-2 h-4 w-4"/>Actualiser</Button>
          {canManage && <Button type="button" variant="outline" onClick={() => setTemplateUploadOpen(true)}><FileUp className="mr-2 h-4 w-4"/>Ajouter un modèle</Button>}
          <Button type="button" onClick={() => setCreateOpen(true)}><FilePlus className="mr-2 h-4 w-4"/>Nouveau dossier</Button>
        </div>
      </header>

      <Card>
        <CardHeader><CardTitle className="text-base">Dossiers contractuels</CardTitle><CardDescription>{filtered.length} dossier(s)</CardDescription></CardHeader>
        <CardContent className="space-y-3">
          <div className="flex flex-wrap items-center gap-2">
            <div className="min-w-[220px] flex-1"><TableSearchInput value={search} onChange={setSearch} placeholder="Référence, nom, e-mail…"/></div>
            <Select value={statusFilter} onValueChange={setStatusFilter}><SelectTrigger className="w-44"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="all">Tous les statuts</SelectItem>{Object.entries(STATUS_LABEL).map(([value,label]) => <SelectItem key={value} value={value}>{label}</SelectItem>)}</SelectContent></Select>
          </div>
          {loading ? <p className="py-8 text-center text-sm text-muted-foreground">Chargement…</p> : filtered.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">Aucun dossier contractuel.</p> :
            <div className="w-full overflow-x-auto"><Table className="min-w-[820px]" exportFileName="agricapital-contrats"><TableHeader><TableRow><TableHead>Référence</TableHead><TableHead>Signataire</TableHead><TableHead>Type</TableHead><TableHead>Statut</TableHead><TableHead>Date</TableHead><TableHead className="text-right">Actions</TableHead></TableRow></TableHeader><TableBody>
              {filtered.map(record => <TableRow key={record.id}>
                <TableCell className="font-mono text-xs">{record.reference}</TableCell>
                <TableCell>{record.subject_name || "—"}</TableCell>
                <TableCell>{TYPE_LABEL[record.contract_type] || record.contract_type}</TableCell>
                <TableCell><Badge variant={statusVariant(record.status) as any}>{STATUS_LABEL[record.status] || record.status}</Badge></TableCell>
                <TableCell className="whitespace-nowrap">{new Date(record.created_at).toLocaleDateString("fr-FR")}</TableCell>
                <TableCell><div className="flex justify-end gap-1"><Button size="sm" variant="outline" onClick={() => { setSelected(record); setDetailOpen(true); }}>Ouvrir</Button>{record.status === "approved" && <Button size="icon" variant="ghost" title="Partager avec OTP" aria-label="Partager avec OTP" onClick={() => { setSelected(record); setShareEmail(""); setShareResult(null); setShareOpen(true); }}><Share2 className="h-4 w-4"/></Button>}{(record.generated_document_path || record.validated_document_path) && <Button size="icon" variant="ghost" title={record.status === "approved" && record.validated_document_path ? "Télécharger le contrat validé" : "Ouvrir le PDF de travail"} aria-label={record.status === "approved" && record.validated_document_path ? "Télécharger le contrat validé" : "Ouvrir le PDF de travail"} onClick={() => void openPdf(record)}><ExternalLink className="h-4 w-4"/></Button>}</div></TableCell>
              </TableRow>)}
            </TableBody></Table></div>}
        </CardContent>
      </Card>

      <Card>
        <CardHeader><CardTitle className="text-base">Bibliothèque des modèles officiels</CardTitle><CardDescription>{templates.length} version(s) active(s) conservée(s) dans le stockage privé.</CardDescription></CardHeader>
        <CardContent className="space-y-2">
          {templates.length ? templates.map(template => <div key={template.id} className="flex flex-wrap items-center justify-between gap-2 rounded-lg border p-3"><div className="min-w-0"><p className="font-medium">{template.label} · v{template.version}</p><p className="truncate text-xs text-muted-foreground">{template.source_file_name}</p></div><Button size="sm" variant="outline" onClick={() => void openTemplate(template)}><ExternalLink className="mr-2 h-4 w-4"/>Ouvrir</Button></div>) : <p className="text-sm text-muted-foreground">Aucun modèle enregistré. Importez les PDF officiels pour activer la préparation contractuelle.</p>}
        </CardContent>
      </Card>

      <Dialog open={templateUploadOpen} onOpenChange={setTemplateUploadOpen}>
        <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl">
          <DialogHeader><DialogTitle>Enregistrer un modèle officiel PDF</DialogTitle></DialogHeader>
          <div className="space-y-3">
            <div className="space-y-1"><Label>Type de modèle</Label><Select value={newTemplateKey} onValueChange={value => { setNewTemplateKey(value); setNewTemplateLabel(TEMPLATE_OPTIONS.find(item => item.value === value)?.label || value); }}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{TEMPLATE_OPTIONS.map(item => <SelectItem key={item.value} value={item.value}>{item.label}</SelectItem>)}</SelectContent></Select></div>
            <div className="space-y-1"><Label>Libellé</Label><Input value={newTemplateLabel} onChange={event => setNewTemplateLabel(event.target.value)}/></div>
            <div className="space-y-1"><Label>Version</Label><Input value={newTemplateVersion} onChange={event => setNewTemplateVersion(event.target.value)}/></div>
            <div className="space-y-1"><Label>Fichier PDF officiel</Label><Input type="file" accept="application/pdf,.pdf" disabled={saving} onChange={event => { const file = event.target.files?.[0]; if (file) void uploadTemplate(file); event.currentTarget.value = ""; }}/></div>
            <p className="text-xs text-muted-foreground">Le fichier est conservé dans le stockage privé. Les versions antérieures restent associées aux dossiers qui les utilisent.</p>
          </div>
        </DialogContent>
      </Dialog>

      <Dialog open={createOpen} onOpenChange={setCreateOpen}>
        <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl">
          <DialogHeader><DialogTitle>Nouveau dossier contractuel</DialogTitle></DialogHeader>
          <div className="grid gap-3 sm:grid-cols-2">
            <div className="space-y-1 sm:col-span-2"><Label>Mode de signature</Label><Select value={intakeMode} onValueChange={value => setIntakeMode(value as "online" | "paper_scan")}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="online">Signature électronique</SelectItem><SelectItem value="paper_scan">Signature physique</SelectItem></SelectContent></Select></div>
            <div className="space-y-1"><Label>Type de dossier</Label><Select value={contractType} onValueChange={value => { setAutoRouteFromClient(false); setOwnerId("none"); setClientId("none"); setContractType(value); const nextKeys = value === "palm_invest" || value === "terra_palm" ? [(["personne_morale", "famille_informelle"].includes(legalPersonType) ? "acquisition_personne_morale" : "acquisition_personne_physique")] : value === "palm_terroir" ? ["palmterroir"] : value === "prestataire_commercial" ? ["prestation_commerciale"] : ["prestataire_technicien", "prestataire_mobilisation_fonciere"].includes(value) ? [] : value === "autre" ? ["attestation_propriete", "procuration"] : ["convention_mise_en_valeur"]; const nextTemplate = templates.find(item => item.template_key === nextKeys[0]) || templates.find(item => nextKeys.includes(item.template_key)); setTemplateKey(nextTemplate?.template_key || ""); setTemplateVersion(nextTemplate?.version || ""); }}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent>{CONTRACT_TYPES.map(item => <SelectItem key={item.value} value={item.value}>{item.label}</SelectItem>)}</SelectContent></Select></div>
            {(contractType === "palm_invest" || contractType === "terra_palm" || contractType === "palm_terroir") && <div className="space-y-1"><Label>Type de client / organisation</Label><Select value={legalPersonType} onValueChange={value => { const next = value as "personne_physique" | "personne_morale" | "famille_informelle"; setLegalPersonType(next); const key = contractType === "palm_terroir" ? "palmterroir" : (next === "personne_morale" || next === "famille_informelle") ? "acquisition_personne_morale" : "acquisition_personne_physique"; const match = templates.find(item => item.template_key === key); setTemplateKey(match?.template_key || ""); setTemplateVersion(match?.version || ""); }}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="personne_physique">Personne physique</SelectItem><SelectItem value="personne_morale">Personne morale</SelectItem><SelectItem value="famille_informelle">Famille / groupement informel</SelectItem></SelectContent></Select></div>}

            <div className="space-y-1 sm:col-span-2"><Label>Modèle de référence</Label><Select value={templateKey + "::" + templateVersion} onValueChange={value => { const [key, version] = value.split("::"); setTemplateKey(key); setTemplateVersion(version); }}><SelectTrigger><SelectValue placeholder={availableTemplates.length ? "Choisir un modèle actif" : "Aucun modèle actif pour ce type"}/></SelectTrigger><SelectContent>{availableTemplates.map(item => <SelectItem key={item.id} value={item.template_key + "::" + item.version}>{item.label} · v{item.version}</SelectItem>)}</SelectContent></Select>{!availableTemplates.length && <p className="text-xs text-destructive">Ajoutez d'abord le PDF officiel de ce type de contrat.</p>}</div>
            <div className="space-y-1"><Label>Version du modèle</Label><Input value={templateVersion} onChange={event => setTemplateVersion(event.target.value)} placeholder="1"/></div>
            {contractType === "convention_mise_en_valeur" ? <div className="space-y-1 sm:col-span-2"><Label>Propriétaire foncier lié (facultatif)</Label><Select value={ownerId} onValueChange={value => { setOwnerId(value); setClientId("none"); setAutoRouteFromClient(false); const owner=owners.find(item=>item.id===value); if(owner){const name=owner.type_proprietaire==="personne_morale"?owner.denomination_sociale:owner.type_proprietaire==="famille_groupement"?(owner.nom_representant||owner.nom_complet):([owner.nom,owner.prenoms].filter(Boolean).join(" ").trim()||owner.nom_complet);setSubjectName(name||"");setSubjectEmail(owner.email||"");setSubjectPhone(owner.telephone||"");setIdentityType(owner.type_piece||"cni");setIdentityNumber(owner.numero_piece||"");} }}><SelectTrigger><SelectValue placeholder="Choisir un propriétaire foncier"/></SelectTrigger><SelectContent><SelectItem value="none">Dossier autonome</SelectItem>{owners.filter(owner=>ownerConventions.some(item=>item.proprietaire_id===owner.id&&item.type_convention==="plante_partage"&&item.statut!=="annulee")).map(owner=><SelectItem key={owner.id} value={owner.id}>{owner.nom_complet||owner.denomination_sociale||owner.nom||"Propriétaire"} {owner.id_unique?"· "+owner.id_unique:""}</SelectItem>)}</SelectContent></Select></div> : <div className="space-y-1"><Label>Client lié (facultatif)</Label><Select value={clientId} onValueChange={value => { setClientId(value); setAutoRouteFromClient(value !== "none"); }}><SelectTrigger><SelectValue placeholder="Dossier autonome"/></SelectTrigger><SelectContent><SelectItem value="none">Dossier autonome</SelectItem>{clients.map(client => <SelectItem key={client.id} value={client.id}>{client.nom_complet || "Client"} {client.id_unique ? "· " + client.id_unique : ""}</SelectItem>)}</SelectContent></Select></div>}
            <div className="space-y-1 sm:col-span-2"><Label>Nom complet du signataire</Label><Input value={subjectName} onChange={event => setSubjectName(event.target.value)} required/></div>
            <div className="space-y-1"><Label>E-mail</Label><Input type="email" value={subjectEmail} onChange={event => setSubjectEmail(event.target.value)}/></div>
            <div className="space-y-1"><Label>Téléphone</Label><Input value={subjectPhone} onChange={event => setSubjectPhone(event.target.value)}/></div>
            <div className="space-y-1"><Label>Type de pièce</Label><Select value={identityType} onValueChange={setIdentityType}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="cni">CNI</SelectItem><SelectItem value="passeport">Passeport</SelectItem><SelectItem value="attestation">Attestation d’identité</SelectItem><SelectItem value="registre_commerce">Registre de commerce</SelectItem><SelectItem value="autre">Autre</SelectItem></SelectContent></Select></div>
            <div className="space-y-1"><Label>Numéro de pièce</Label><Input value={identityNumber} onChange={event => setIdentityNumber(event.target.value)}/></div>
            <div className="space-y-1 sm:col-span-2"><Label>Note de préparation interne</Label><Textarea rows={2} value={preparationNote} onChange={event => setPreparationNote(event.target.value)}/></div>
          </div>
          <div className="flex justify-end"><Button disabled={saving || (!subjectName.trim() && clientId === "none" && ownerId === "none") || (!autoRouteFromClient && !availableTemplates.some(item => item.template_key === templateKey && item.version === templateVersion))} onClick={() => void createDraft()}>{saving ? "Création…" : "Créer et générer le contrat"}</Button></div>
        </DialogContent>
      </Dialog>

      <Dialog open={detailOpen} onOpenChange={open => { setDetailOpen(open); if (!open) { setSelected(null); setReviewComment(""); } }}>
        <DialogContent className="max-h-[92dvh] overflow-y-auto sm:max-w-2xl">
          {selected && <>
            <DialogHeader><DialogTitle>{selected.reference}</DialogTitle></DialogHeader>
            <div className="flex flex-wrap items-center gap-2"><Badge variant={statusVariant(selected.status) as any}>{STATUS_LABEL[selected.status] || selected.status}</Badge><Badge variant="outline">{TYPE_LABEL[selected.contract_type] || selected.contract_type}</Badge></div>
            <div className="grid gap-2 sm:grid-cols-2 text-sm"><p><strong>Signataire :</strong> {selected.subject_name || "—"}</p><p><strong>E-mail :</strong> {selected.subject_email || "—"}</p><p><strong>Modèle :</strong> {selected.template_key || "—"} · v{selected.template_version || "—"}</p><p><strong>Collecte :</strong> {selected.intake_mode === "paper_scan" ? "Papier numérisé" : "En ligne"}</p></div>
            {selected.status === "draft" && selected.owner_auth_user_id === user?.id && <>
              <div className="space-y-2 rounded-lg border p-3">
                <p className="text-sm font-semibold">Pièces d'identité</p>
                <p className="text-xs text-muted-foreground">Type : {selected.identity_type || "—"} · Numéro : {selected.identity_number || "—"}</p>
                <div className="grid gap-2 sm:grid-cols-3">
                  {([{kind:"identity_portrait",label:"Portrait"},{kind:"identity_front",label:"Recto"},{kind:"identity_back",label:"Verso"}] as const).map(item => <label key={item.kind} className="space-y-1 text-xs"><span className="block font-medium">{item.label}</span><Input type="file" accept="image/*,application/pdf" disabled={saving} onChange={event => { const file = event.target.files?.[0]; if (file) void uploadFile(file, item.kind); event.currentTarget.value = ""; }}/><span className="text-muted-foreground">{selected[item.kind === "identity_portrait" ? "identity_portrait_path" : item.kind === "identity_front" ? "identity_front_path" : "identity_back_path"] ? "Pièce ajoutée" : "Aucun fichier"}</span></label>)}
                </div>
              </div>

              <div className="space-y-2 rounded-lg border p-3">
                <p className="text-sm font-semibold">Pièces d'identité</p>
                <p className="text-xs text-muted-foreground">Type : {selected.identity_type || "—"} · Numéro : {selected.identity_number || "—"}</p>
                <div className="grid gap-2 sm:grid-cols-3">
                  {([{kind:"identity_portrait",label:"Portrait"},{kind:"identity_front",label:"Recto"},{kind:"identity_back",label:"Verso"}] as const).map(item => <label key={item.kind} className="space-y-1 text-xs"><span className="block font-medium">{item.label}</span><Input type="file" accept="image/*,application/pdf" disabled={saving} onChange={event => { const file = event.target.files?.[0]; if (file) void uploadFile(file, item.kind); event.currentTarget.value = ""; }}/><span className="text-muted-foreground">{selected[item.kind === "identity_portrait" ? "identity_portrait_path" : item.kind === "identity_front" ? "identity_front_path" : "identity_back_path"] ? "Pièce ajoutée" : "Aucun fichier"}</span></label>)}
                </div>
              </div>

              {selected.intake_mode === "paper_scan" && <div className="space-y-2 rounded-lg border p-3">
                <Label className="flex items-center gap-2"><FileUp className="h-4 w-4"/>Contrat papier signé — scan PDF</Label>
                <Input type="file" accept="application/pdf,.pdf" disabled={saving} onChange={event => { const file = event.target.files?.[0]; if (file) void uploadFile(file, "pdf"); event.currentTarget.value = ""; }}/>
                <p className="text-xs text-muted-foreground">{selected.generated_document_path ? "Scan enregistré." : "Joignez le contrat signé numérisé."}</p>
              </div>}
              {selected.intake_mode === "online" && <div className="space-y-3 rounded-lg border p-3">
                <p className="text-sm font-semibold">Contrat dynamique complet</p>
                <Button type="button" variant="outline" className="w-full" disabled={saving || !selected.template_key || !selected.subject_name} onClick={() => void generatePdf()}>{saving ? "Génération…" : selected.generated_document_path ? "Régénérer le contrat complet" : "Générer le contrat complet"}</Button>
                <p className="text-xs text-muted-foreground">{selected.generated_document_path ? "Modèle officiel, clauses d’origine, données du client, formule, tableaux et échéancier intégrés." : "Le contrat sera construit à partir du modèle officiel et des données enregistrées dans la fiche client et l’acquisition."}</p>
                {clientCanSign ? <>
                  <Label className="flex items-center gap-2"><ShieldCheck className="h-4 w-4"/>Votre signature manuscrite</Label>
                  <SignaturePad onChange={setSignatureDraft} disabled={saving}/>
                  <Button type="button" className="w-full" disabled={saving || !signatureDraft} onClick={() => void saveSignature()}>Accepter et signer le contrat</Button>
                  <p className="text-xs text-muted-foreground">En signant, vous confirmez avoir lu et accepté le contrat. La signature est enregistrée sous votre compte.</p>
                </> : <p className="rounded-md border bg-muted/30 p-3 text-xs text-muted-foreground">Le titulaire du dossier doit ouvrir sa propre session pour lire et signer. Un commercial ou un agent AgriCapital ne peut pas signer à sa place.</p>}
              </div>}
              <Button className="w-full" disabled={saving || !selected.generated_document_path || (selected.intake_mode === "online" && !selected.signature_path)} onClick={() => void submit()}><Send className="mr-2 h-4 w-4"/>Soumettre pour validation</Button>
            </>}
            {canReview && ["submitted", "in_review"].includes(selected.status) && selected.owner_auth_user_id !== user?.id && <div className="space-y-2 rounded-lg border p-3"><Label>Commentaire de validation / motif de refus</Label><Textarea rows={3} value={reviewComment} onChange={event => setReviewComment(event.target.value)} placeholder="Motif obligatoire en cas de refus"/><div className="flex flex-wrap justify-end gap-2"><Button variant="destructive" disabled={saving || !reviewComment.trim()} onClick={() => void review("reject")}><XCircle className="mr-2 h-4 w-4"/>Refuser</Button><Button disabled={saving} onClick={() => void review("approve")}><CheckCircle2 className="mr-2 h-4 w-4"/>Valider l'étape</Button></div></div>}
            {selected.status === "approved" && <div className="space-y-2 rounded-lg border p-3"><p className="text-sm font-semibold">Liens de partage</p>{shares.length ? shares.map(share => <div key={share.id} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2 text-xs"><div className="min-w-0"><p className="font-medium">{(share.recipients || []).map((recipient: any) => recipient.email).join(", ") || "Destinataire non défini"}</p><p className="text-muted-foreground">Expire le {share.expires_at ? new Date(share.expires_at).toLocaleString("fr-FR") : "—"}</p></div><div className="flex items-center gap-2"><Badge variant={share.revoked_at ? "destructive" : "outline"}>{share.revoked_at ? "Révoqué" : "Actif"}</Badge>{!share.revoked_at && (share.created_by === user?.id || canManage) && <Button size="sm" variant="destructive" disabled={saving} onClick={() => void revokeShare(share.id)}>Révoquer</Button>}</div></div>) : <p className="text-xs text-muted-foreground">Aucun partage créé.</p>}</div>}
            {(selected.generated_document_path || selected.validated_document_path) && <Button variant="outline" onClick={() => void openPdf(selected)}><ExternalLink className="mr-2 h-4 w-4"/>{selected.status === "approved" && selected.validated_document_path ? "Télécharger le contrat validé" : "Ouvrir le PDF de travail"}</Button>}
            {selected.status === "approved" && selected.verification_code && <div className="flex flex-col items-center gap-2 rounded-lg border p-3"><QRCodeSVG value={window.location.origin + "/verification-contrat?code=" + encodeURIComponent(selected.verification_code)} size={148}/><p className="font-mono text-xs">{selected.verification_code}</p><a className="text-xs text-primary underline" href={"/verification-contrat?code=" + encodeURIComponent(selected.verification_code)} target="_blank" rel="noreferrer">Ouvrir la vérification publique</a><Button type="button" variant="outline" onClick={() => { setShareEmail(""); setShareResult(null); setShareOpen(true); }}><Share2 className="mr-2 h-4 w-4"/>Créer un partage OTP</Button></div>}
          </>}
        </DialogContent>
      </Dialog>
      <Dialog open={shareOpen} onOpenChange={open => { setShareOpen(open); if (!open) setShareResult(null); }}>
        <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-xl">
          <DialogHeader><DialogTitle>Partager le document approuvé</DialogTitle></DialogHeader>
          {!shareResult ? <div className="space-y-3">
            <div className="space-y-1"><Label>E-mail du destinataire autorisé</Label><Input type="email" value={shareEmail} onChange={event => setShareEmail(event.target.value)} placeholder="destinataire@exemple.ci"/></div>
            <div className="space-y-1"><Label>Durée du lien</Label><Select value={shareExpires} onValueChange={setShareExpires}><SelectTrigger><SelectValue/></SelectTrigger><SelectContent><SelectItem value="1">24 heures</SelectItem><SelectItem value="7">7 jours</SelectItem><SelectItem value="15">15 jours</SelectItem><SelectItem value="30">30 jours</SelectItem></SelectContent></Select></div>
            <p className="text-xs text-muted-foreground">Le lien est remis ici et le code à usage unique est envoyé séparément à l’adresse du destinataire.</p>
            <div className="flex justify-end"><Button disabled={saving || !shareEmail.trim()} onClick={() => void createShare()}>{saving ? "Génération…" : "Générer le lien et le code"}</Button></div>
          </div> : <div className="space-y-3">
            <div className="rounded-lg border p-3"><Label>Lien privé</Label><p className="mt-1 break-all text-xs">{shareResult.share_url}</p><Button className="mt-2" size="sm" variant="outline" onClick={() => void copyValue(shareResult.share_url)}><Copy className="mr-2 h-4 w-4"/>Copier le lien</Button></div>
            <div className="rounded-lg border p-3"><p className="text-sm font-medium">Code OTP envoyé par e-mail</p><p className="mt-1 break-all text-xs text-muted-foreground">Destinataire : {shareResult.otp_recipient}</p><p className="mt-1 text-xs text-muted-foreground">Valide jusqu’au {new Date(shareResult.otp_expires_at).toLocaleString("fr-FR")}. Le code n’est pas affiché dans le CRM.</p></div>
            <p className="text-xs text-muted-foreground">Lien valable jusqu’au {new Date(shareResult.expires_at).toLocaleString("fr-FR")}. Le partage est journalisé.</p>
          </div>}
        </DialogContent>
      </Dialog>

    </div>
  );

  return <ProtectedRoute requiredAnyPermission={["documents.view", "foncier.view", "clients.view", "parametres.manage_users"]}><MainLayout>{content}</MainLayout></ProtectedRoute>;
}
