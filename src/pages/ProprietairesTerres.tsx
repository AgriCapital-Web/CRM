import { sortByCrmIdentifier } from "@/lib/crmIdentifierSort";
import { useState, useEffect } from "react";
import { Link, useNavigate, useSearchParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { PERMISSIONS } from "@/lib/roles";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useAuth } from "@/hooks/useAuth";
import FoncierLeadDialog from "@/components/foncier/FoncierLeadDialog";
import FoncierMobilizerReferralDialog from "@/components/foncier/FoncierMobilizerReferralDialog";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Badge } from "@/components/ui/badge";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Checkbox } from "@/components/ui/checkbox";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Search, Plus, Users, MapPin, Layers, Upload, FileText, MoreHorizontal, Archive, Flag, RotateCcw, Paperclip } from "lucide-react";
import { useUserZones } from "@/hooks/useUserZones";
import GeographieCascade from "@/components/common/GeographieCascade";
import { uploadFile as uploadToStorage } from "@/utils/storage";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import ContactLauncher from "@/components/common/ContactLauncher";
import PieceTypeSelect from "@/components/common/PieceTypeSelect";
import RelationshipSelect from "@/components/common/RelationshipSelect";
import FileUploadVisual from "@/components/ui/file-upload-visual";
import { offlineInsert, offlineUpdate } from "@/lib/offlineWrite";
import { getCachedItems, STORES } from "@/lib/offlineDb";
import { getSafeErrorMessage } from "@/lib/safeError";
import { formatRecipientName, formatTableRecipientName, formatTablePersonName } from "@/lib/utils";

const ANNEXES_CONVENTION: Array<{ field: string; label: string; obligatoire?: boolean; facultative?: boolean; when?: string }> = [
  { field: "annexe_1_copies_identite_signataires", label: "Annexe 1 — Pièces d’identité du propriétaire et des signataires", obligatoire: true },
  { field: "annexe_2_pv_consentement_familial", label: "Annexe 2 — Procès-verbal de consentement familial signé", when: "famille_groupement" },
  { field: "annexe_3_procuration_mandataire", label: "Annexe 3 — Procuration du mandataire signée", when: "mandataire" },
  { field: "annexe_4_attestation_droit_foncier", label: "Annexe 4 — Attestation de propriété ou de droit foncier (peut être jointe ultérieurement)", facultative: true },
];

const createInitialAnnexStatuses = (): Record<string, "joint" | "a_fournir"> =>
  ANNEXES_CONVENTION.reduce<Record<string, "joint" | "a_fournir">>((acc, a) => {
    acc[a.field] = "a_fournir";
    return acc;
  }, {});

const displayOwnerName = (owner: any) => owner?.type_proprietaire === "personne_physique" ? formatRecipientName(owner?.nom_complet, "client", owner?.nom, owner?.prenoms) : (owner?.denomination_sociale || owner?.nom_complet || "Propriétaire");
const displayOwnerTableName = (owner: any) => owner?.type_proprietaire === "personne_physique" ? formatTableRecipientName(owner?.nom_complet, "client", owner?.nom, owner?.prenoms) : formatTablePersonName(owner?.denomination_sociale || owner?.nom_complet || "Propriétaire");

const ProprietairesTerres = () => {
  const navigate = useNavigate();
  const { user, userRoles } = useAuth();
  const isFoncierRole = userRoles.length === 1 && ["mobilisateur_foncier", "superviseur_mobilisation_fonciere", "responsable_foncier"].includes(userRoles[0]);
  const { can } = usePermissions();
  const canCreateProprietaire = can("proprietaires.create");
  const canEditProprietaire = can("proprietaires.update");
  const canValidateOwners = can("proprietaires.validate");
  const canUpdateParcels = can("parcelles.update");
  const [searchParams] = useSearchParams();
  const conversionLeadId = searchParams.get("lead_id");
  const conversionProspectId = searchParams.get("prospect_id");
  const [proprietaires, setProprietaires] = useState<any[]>([]);
  const [conventions, setConventions] = useState<any[]>([]);
  const [lots, setLots] = useState<any[]>([]);
  const [parcelles, setParcelles] = useState<any[]>([]);
  const [litiges, setLitiges] = useState<any[]>([]);
  const [showArchived, setShowArchived] = useState(false);
  const [litigeOpen, setLitigeOpen] = useState(false);
  const [selectedParcel, setSelectedParcel] = useState<any>(null);
  const [litigeMotif, setLitigeMotif] = useState("");
  const [litigeDescription, setLitigeDescription] = useState("");
  const [litigeFiles, setLitigeFiles] = useState<File[]>([]);
  const [savingLitige, setSavingLitige] = useState(false);
  const [loading, setLoading] = useState(true);
  const [searchTerm, setSearchTerm] = useState("");
  const [pendingOnly, setPendingOnly] = useState(searchParams.get("validation") === "a_valider");
  const [isFormOpen, setIsFormOpen] = useState(false);
  const [foncierLeadOpen, setFoncierLeadOpen] = useState(false);
  const [mobilizerReferralOpen, setMobilizerReferralOpen] = useState(false);
  const [editingOwner, setEditingOwner] = useState<any>(null);
  const [ownerReadOnly, setOwnerReadOnly] = useState(false);
  const [activeFormTab, setActiveFormTab] = useState("identite");
  const [districts, setDistricts] = useState<any[]>([]);
  const [regions, setRegions] = useState<any[]>([]);
  const [departements, setDepartements] = useState<any[]>([]);
  const [sousPrefectures, setSousPrefectures] = useState<any[]>([]);
  const [uploading, setUploading] = useState(false);
  const { toast } = useToast();
  const { fetchFilteredDistricts, fetchFilteredRegions, fetchFilteredDepartements, fetchFilteredSousPrefectures } = useUserZones();

  const [formData, setFormData] = useState<Record<string, any>>({
    type_proprietaire: "personne_physique",
    civilite: "", nom: "", prenoms: "", date_naissance: "", lieu_naissance: "",
    nom_pere: "", nom_mere: "",
    denomination_sociale: "", numero_enregistrement: "",
    nombre_membres: "", nom_representant: "",
    telephone: "", telephone_indicatif: "", telephone_local: "", telephone_secondaire: "", telephone_secondaire_indicatif: "", telephone_secondaire_local: "", telephone_principal_whatsapp: false, telephone_secondaire_whatsapp: false, whatsapp: "", whatsapp_indicatif: "", whatsapp_local: "", email: "",
    type_piece: "", numero_piece: "", date_delivrance_piece: "",
    lieu_residence: "",
    district_id: "", region_id: "", departement_id: "", sous_prefecture_id: "", village_id: "", village: "", localite: "",
    surface_totale_declaree_ha: "", surface_campagne_ha: "", coordonnees_gps: "", date_signature_convention: "",
    type_convention: "plante_partage", part_agricapital_pct: "50", nombre_lots_agricapital: "",
    statut_foncier: "coutumier", reference_cadastrale: "",
    limites_nord: "", limites_sud: "", limites_est: "", limites_ouest: "",
    servitudes: "", croquis_joint: false,
    plantation_partagee_activee: true, plantation_surface_cible_ha: "",
    plantation_type_culture: "Palmier à huile", plantation_densite_plants: "143", plantation_date_activation: "",
    co_titulaire_type: "cotitulaire", co_titulaire_nom: "", co_titulaire_lien: "", co_titulaire_piece: "", co_titulaire_numero_piece: "", co_titulaire_telephone: "", co_titulaire_telephone_indicatif: "", co_titulaire_telephone_local: "",
    notes: "",
  });

  const [files, setFiles] = useState<{ [key: string]: File | null }>({
    photo_profil: null, cni_recto: null, cni_verso: null, convention_signee: null,
  });
  const [annexStatuses, setAnnexStatuses] = useState<Record<string, "joint" | "a_fournir">>(createInitialAnnexStatuses);

  const fetchData = async () => {
    try {
      if (!navigator.onLine) {
        const [cachedOwners, cachedConventions, cachedLots, cachedParcelles] = await Promise.all([
          getCachedItems(STORES.PROPRIETAIRES_TERRES),
          getCachedItems(STORES.CONVENTIONS_FONCIERES),
          getCachedItems(STORES.LOTS_HECTARES),
          getCachedItems(STORES.PARCELLES),
        ]);
        setProprietaires(sortByCrmIdentifier(cachedOwners));
        setConventions(cachedConventions);
        setLots(cachedLots);
        setParcelles(cachedParcelles);
        setLitiges([]);
        setLoading(false);
        return;
      }
      const [ownersRes, conventionsRes, lotsRes, parcelsRes, disputesRes] = await Promise.all([
        (supabase as any).from("proprietaires_terres")
          .select("*, districts(nom), regions(nom), departements(nom), sous_prefectures(nom), parcelles(count)")
          .order("created_at", { ascending: false }),
        (supabase as any).from("conventions_foncieres")
          .select("id,proprietaire_id,parcelle_id,surface_totale_ha,part_proprietaire_ha,part_agricapital_ha,nombre_lots_agricapital,statut"),
        (supabase as any).from("lots_hectares")
          .select("id,parcelle_id,convention_id,client_id,surface_ha,surface_attribuee_ha,surface_disponible_ha,statut,part_type"),
        (supabase as any).from("parcelles").select("*").order("created_at", { ascending: false }),
        (supabase as any).from("foncier_parcelle_litiges").select("id,parcelle_id,convention_id,motif,description,documents,statut,created_at,created_by").order("created_at", { ascending: false }),
      ]);
      if (ownersRes.error) throw ownersRes.error;
      if (conventionsRes.error) throw conventionsRes.error;
      if (lotsRes.error) throw lotsRes.error;
      if (parcelsRes.error) throw parcelsRes.error;
      if (disputesRes.error) throw disputesRes.error;
      setProprietaires(ownersRes.data || []);
      setConventions(conventionsRes.data || []);
      setLots(lotsRes.data || []);
      setParcelles(parcelsRes.data || []);
      setLitiges(disputesRes.data || []);
    } catch (e: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(e) });
    } finally { setLoading(false); }
  };

  useEffect(() => { fetchData(); loadDistricts(); }, []);
  useEffect(() => {
    const editId = searchParams.get("edit_id");
    if (!editId) return;
    let active = true;
    void (async () => {
      const { data, error } = await (supabase as any).from("proprietaires_terres").select("*").eq("id", editId).maybeSingle();
      if (!active) return;
      if (error || !data) {
        toast({ variant: "destructive", title: "Dossier indisponible", description: "Impossible d'ouvrir le formulaire de modification du propriétaire." });
        return;
      }
      setEditingOwner(data);
      setOwnerReadOnly(true);
      setFormData((current:any) => Object.fromEntries(Object.keys(current).map((key) => {
        const value = data[key];
        return [key, value == null ? (typeof current[key] === "boolean" ? false : "") : String(value)];
      })));
      setFiles({ photo_profil: null, cni_recto: null, cni_verso: null, convention_signee: null });
      const { data: existingAnnexes } = await (supabase as any)
        .from("documents_convention")
        .select("type_document,statut,fichier_url,created_at")
        .eq("proprietaire_id", editId)
        .order("created_at", { ascending: false });
      const annexAliases:Record<string,string> = {
        annexe_1_copies_identite_signataires:"annexe_1_copies_identite_signataires",
        annexe_6_copies_cni_signataires:"annexe_1_copies_identite_signataires",
        annexe_2_pv_consentement_familial:"annexe_2_pv_consentement_familial",
        annexe_3_procuration_mandataire:"annexe_3_procuration_mandataire",
        annexe_5_procuration_mandataire:"annexe_3_procuration_mandataire",
        annexe_4_attestation_droit_foncier:"annexe_4_attestation_droit_foncier",
        convention_signee:"convention_signee",
      };
      const previewValues:Record<string,string> = {};
      const statusValues:Record<string,"joint"|"a_fournir"> = {};
      for (const doc of existingAnnexes || []) {
        const field=annexAliases[doc.type_document];
        if(!field || previewValues[field+"_url"]) continue;
        const rawUrl=doc.fichier_url||"";
        previewValues[field+"_url"]=rawUrl.startsWith("http")
          ? rawUrl
          : (supabase as any).storage.from("documents").getPublicUrl(rawUrl).data.publicUrl;
        statusValues[field]=doc.fichier_url ? "joint" : "a_fournir";
      }
      setFormData((current:any)=>({...current,...previewValues}));
      setAnnexStatuses((current)=>({...current,...statusValues}));
      setIsFormOpen(true);
    })();
    return () => { active = false; };
  }, [searchParams]);
  useEffect(() => {
    if (!conversionLeadId) return;
    setFormData((current:any) => ({
      ...current,
      nom: searchParams.get("nom") || current.nom,
      prenoms: searchParams.get("prenoms") || current.prenoms,
      telephone: searchParams.get("telephone") || current.telephone,
      whatsapp: searchParams.get("whatsapp") || current.whatsapp,
      email: searchParams.get("email") || current.email,
      district_id: searchParams.get("district_id") || current.district_id,
      region_id: searchParams.get("region_id") || current.region_id,
      departement_id: searchParams.get("departement_id") || current.departement_id,
      sous_prefecture_id: searchParams.get("sous_prefecture_id") || current.sous_prefecture_id,
      village: searchParams.get("village") || current.village,
      lieu_residence: searchParams.get("lieu_residence") || current.lieu_residence,
    }));
    setIsFormOpen(true);
  }, [conversionLeadId, searchParams]);
  const loadDistricts = async () => { setDistricts(await fetchFilteredDistricts()); };

  const handleDistrictChange = async (v: string) => {
    setFormData(f => ({ ...f, district_id: v, region_id: "", departement_id: "", sous_prefecture_id: "" }));
    setRegions(await fetchFilteredRegions(v));
    setDepartements([]); setSousPrefectures([]);
  };
  const handleRegionChange = async (v: string) => {
    setFormData(f => ({ ...f, region_id: v, departement_id: "", sous_prefecture_id: "" }));
    setDepartements(await fetchFilteredDepartements(v));
    setSousPrefectures([]);
  };
  const handleDeptChange = async (v: string) => {
    setFormData(f => ({ ...f, departement_id: v, sous_prefecture_id: "" }));
    setSousPrefectures(await fetchFilteredSousPrefectures(v));
  };

  const uploadFile = async (bucket: string, file: File, folder: string): Promise<string | null> => {
    const result = await uploadToStorage(bucket, file, folder);
    if (!result?.url) throw new Error(`Upload impossible: ${file.name}`);
    return result.url;
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (editingOwner ? !canEditProprietaire : !canCreateProprietaire) {
      toast({ variant: "destructive", title: "Accès refusé", description: editingOwner ? "Votre rôle ne permet pas de modifier ce propriétaire foncier." : "Votre rôle ne permet pas de créer un propriétaire foncier." });
      return;
    }
    if (!formData.district_id || !formData.region_id || !formData.departement_id) {
      setActiveFormTab("localisation");
      toast({ variant: "destructive", title: "Localisation incomplète", description: "Sélectionnez le district, la région et le département correspondant à votre périmètre avant d’enregistrer." });
      return;
    }
    const type = formData.type_proprietaire;
    if (type === "personne_physique" && (!formData.civilite || !formData.nom.trim())) {
      setActiveFormTab("identite");
      toast({ variant: "destructive", title: "Informations manquantes", description: "Renseignez la civilité et le nom du propriétaire." });
      return;
    }
    if (type === "personne_morale" && (!formData.denomination_sociale.trim() || !formData.nom_representant.trim())) {
      setActiveFormTab("identite");
      toast({ variant: "destructive", title: "Informations manquantes", description: "Renseignez la dénomination sociale et le représentant." });
      return;
    }
    if (type === "famille_groupement" && (!formData.nom.trim() || !formData.nom_representant.trim())) {
      setActiveFormTab("identite");
      toast({ variant: "destructive", title: "Informations manquantes", description: "Renseignez le nom du groupement et son représentant." });
      return;
    }
    if (!String(formData.telephone || "").trim()) {
      setActiveFormTab("identite");
      toast({ variant: "destructive", title: "Téléphone obligatoire", description: "Renseignez le numéro de téléphone du propriétaire." });
      return;
    }
    const totalSurface = Number(formData.surface_totale_declaree_ha || 0);
    if (!Number.isFinite(totalSurface) || totalSurface <= 0) {
      setActiveFormTab("parcelle");
      toast({ variant: "destructive", title: "Superficie invalide", description: "La superficie totale doit être supérieure à 0 ha." });
      return;
    }
    if ((formData.type_convention || "plante_partage") === "plante_partage") {
      const campaignSurface = Number(formData.surface_campagne_ha || 0);
      if (!Number.isFinite(campaignSurface) || campaignSurface <= 0 || campaignSurface > totalSurface) {
        setActiveFormTab("parcelle");
        toast({ variant: "destructive", title: "Superficie de campagne invalide", description: "La superficie de campagne doit être supérieure à 0 ha et ne pas dépasser la superficie totale." });
        return;
      }
    }
    setUploading(true);
    try {
      const currentUser = user;
      if (!currentUser) throw new Error("Session utilisateur introuvable");
      if (!user) throw new Error("Non authentifié");
      const applicableAnnexes = ANNEXES_CONVENTION.filter((a:any) =>
        (!a.when || (a.when === "famille_groupement" && formData.type_proprietaire === "famille_groupement") || (a.when === "mandataire" && formData.co_titulaire_type === "mandataire"))
      );
      const missingAnnex = applicableAnnexes.find((a:any) => annexStatuses[a.field] === "joint" && !files[a.field]);
      if (missingAnnex) throw new Error(`${missingAnnex.label}: fichier obligatoire si “Joint” est coché`);

      let photo_profil_url = editingOwner?.photo_profil_url || null, fichier_piece_recto_url = editingOwner?.fichier_piece_recto_url || null, fichier_piece_verso_url = editingOwner?.fichier_piece_verso_url || null;
      const annexUploads: Record<string, string | null> = {};
      const isOnline = navigator.onLine;
      // uploadToStorage conserve aussi les blobs en IndexedDB hors ligne : on
      // garde donc les chemins des pièces au lieu de déclarer les annexes absentes.
      if (files.photo_profil) photo_profil_url = await uploadFile('photos-profils', files.photo_profil, user.id);
      if (files.cni_recto) fichier_piece_recto_url = await uploadFile('pieces-identite', files.cni_recto, `proprietaires/${user.id}/pieces`);
      if (files.cni_verso) fichier_piece_verso_url = await uploadFile('pieces-identite', files.cni_verso, `proprietaires/${user.id}/pieces`);
      for (const annexe of applicableAnnexes) {
        const file = files[annexe.field];
        annexUploads[annexe.field] = file ? await uploadFile('documents-fonciers', file, `conventions/${user.id}/annexes`) : null;
      }
      const conventionSignedUrl = files.convention_signee
        ? await uploadFile("documents-fonciers", files.convention_signee, `conventions/${user.id}/signed`)
        : null;

      const nomComplet = formData.type_proprietaire === 'personne_morale' 
        ? formData.denomination_sociale 
        : formData.type_proprietaire === 'famille_groupement'
        ? formData.nom_representant
        : `${formData.nom} ${formData.prenoms}`.trim();

      const surfaceTotale = formData.surface_totale_declaree_ha ? parseFloat(formData.surface_totale_declaree_ha) : null;
      const typeConvention = formData.type_convention || "plante_partage";
      const agriPct = typeConvention === "achat" ? 100 : 50;
      const ownerPct = 100 - agriPct;
      const partAgriHa = surfaceTotale ? (surfaceTotale * agriPct) / 100 : null;
      const partProprietaireHa = surfaceTotale ? (surfaceTotale * ownerPct) / 100 : null;
      const nombreLots = Number((partAgriHa || 0).toFixed(2));
      const cautionTotale = typeConvention === "plante_partage" && partProprietaireHa ? partProprietaireHa * 25000 : 0;
      const gps = String(formData.coordonnees_gps || "").split(/[,;\s]+/).map(Number).filter(Number.isFinite);
      const gpsLat = gps.length >= 2 ? gps[0] : null;
      const gpsLng = gps.length >= 2 ? gps[1] : null;

      const propPayload: any = {
        nom_complet: nomComplet,
        nom: formData.nom || nomComplet,
        type_proprietaire: formData.type_proprietaire,
        civilite: formData.civilite || null,
        prenoms: formData.prenoms || null,
        lieu_naissance: formData.lieu_naissance || null,
        nom_pere: formData.nom_pere || null,
        nom_mere: formData.nom_mere || null,
        denomination_sociale: formData.denomination_sociale || null,
        numero_enregistrement: formData.numero_enregistrement || null,
        nom_representant: formData.nom_representant || null,
        telephone: formData.telephone, telephone_indicatif: formData.telephone_indicatif || null, telephone_local: formData.telephone_local || null,
        telephone_secondaire: formData.telephone_secondaire || null, telephone_secondaire_indicatif: formData.telephone_secondaire_indicatif || null, telephone_secondaire_local: formData.telephone_secondaire_local || null,
        telephone_principal_whatsapp: !!formData.telephone_principal_whatsapp, telephone_secondaire_whatsapp: !!formData.telephone_secondaire_whatsapp,
        whatsapp: formData.telephone_principal_whatsapp ? formData.telephone : formData.telephone_secondaire_whatsapp ? (formData.telephone_secondaire || null) : null, whatsapp_indicatif: null, whatsapp_local: null,

        lieu_residence: formData.lieu_residence || null,
        numero_piece: formData.numero_piece || null,
        photo_profil_url, fichier_piece_recto_url, fichier_piece_verso_url,
        district_id: formData.district_id || null,
        region_id: formData.region_id || null,
        departement_id: formData.departement_id || null,
        sous_prefecture_id: formData.sous_prefecture_id || null,
        village_id: formData.village_id || null,
        village: formData.village || formData.localite || null,
        nombre_membres: formData.nombre_membres ? parseInt(formData.nombre_membres) : null,
        date_naissance: formData.date_naissance || null,
        date_delivrance_piece: formData.date_delivrance_piece || null,
        type_piece: formData.type_piece || null,
        email: formData.email || null,
        statut_foncier: formData.statut_foncier || "coutumier",
        reference_cadastrale: formData.reference_cadastrale || null,
        coordonnees_gps: formData.coordonnees_gps || null,
        surface_totale_declaree_ha: surfaceTotale,
        surface_campagne_ha: Number(formData.surface_campagne_ha || 0) || null,
        part_proprietaire_pct: ownerPct,
        part_agricapital_pct: agriPct,
        nombre_lots_agricapital: nombreLots,
        part_proprietaire_ha: partProprietaireHa,
        part_agricapital_ha: partAgriHa,
        caution_par_ha: typeConvention === "plante_partage" ? 25000 : 0,
        caution_totale: cautionTotale,
        limites_nord: formData.limites_nord || null,
        limites_sud: formData.limites_sud || null,
        limites_est: formData.limites_est || null,
        limites_ouest: formData.limites_ouest || null,
        servitudes: formData.servitudes || null,
        croquis_joint: formData.croquis_joint,
        co_titulaire_nom: formData.co_titulaire_nom || null,
        co_titulaire_lien: formData.co_titulaire_type === "mandataire" ? null : (formData.co_titulaire_lien || null),
        co_titulaire_piece: formData.co_titulaire_piece || null,
        co_titulaire_numero_piece: formData.co_titulaire_numero_piece || null,
        co_titulaire_telephone: formData.co_titulaire_telephone || null,
        co_titulaire_telephone_indicatif: formData.co_titulaire_telephone_indicatif || null,
        co_titulaire_telephone_local: formData.co_titulaire_telephone_local || null,
        co_titulaire_type: formData.co_titulaire_type || "cotitulaire",
        notes: formData.notes || null,
        created_by: currentUser.id,
        updated_by: user.id,
        statut: "en_attente_validation",
        validation_statut: "a_valider",
        validated_by: null,
        validated_at: null,
      };
      if (editingOwner) {
        const { error: updateError } = await offlineUpdate("proprietaires_terres", editingOwner.id, {
          ...propPayload,
          updated_by: currentUser.id,
          // Une modification ne réinitialise pas l'état de validation du dossier.
          statut: editingOwner.statut,
          validation_statut: editingOwner.validation_statut,
          validated_by: editingOwner.validated_by,
          validated_at: editingOwner.validated_at,
        });
        if (updateError) throw updateError;
        if (conventionSignedUrl) {
          const { data: existingConventionDocument, error: lookupError } = await (supabase as any)
            .from("documents_convention")
            .select("id")
            .eq("proprietaire_id", editingOwner.id)
            .eq("type_document", "convention_signee")
            .maybeSingle();
          if (lookupError) throw lookupError;
          const conventionDocumentPayload = {
            proprietaire_id: editingOwner.id,
            type_document: "convention_signee",
            designation: "Convention de mise en valeur agricole signée",
            statut: "joint",
            fichier_url: conventionSignedUrl,
            uploaded_by: currentUser.id,
          };
          const savedDocument = existingConventionDocument
            ? await offlineUpdate("documents_convention", existingConventionDocument.id, conventionDocumentPayload)
            : await offlineInsert("documents_convention", conventionDocumentPayload);
          if (savedDocument.error) throw savedDocument.error;
        }
        toast({ title: "Propriétaire mis à jour", description: "Les informations et les nouveaux fichiers ont été enregistrés." });
        setIsFormOpen(false);
        setEditingOwner(null);
        setFiles({ photo_profil: null, cni_recto: null, cni_verso: null, convention_signee: null });
        await fetchData();
        return;
      }
      const { data: proprietaire, error } = await offlineInsert("proprietaires_terres", propPayload);
      if (error) throw error;

      let parcelleId: string | null = null;
      if (surfaceTotale) {
        const { data: parcelle, error: parcelleError } = await offlineInsert("parcelles", {
          proprietaire_id: proprietaire.id,
          nom: `${nomComplet} — ${formData.village || "Parcelle PP"}`,
          surface_totale_ha: surfaceTotale,
          mode_surface: typeConvention === "achat" ? "achat" : "plante_partage",
          surface_proprietaire_ha: partProprietaireHa || 0,
          surface_agricapital_ha: partAgriHa || 0,
          surface_attribuee_ha: 0,
          plantation_partagee_activee: typeConvention === "plante_partage",
          plantation_surface_cible_ha: Number(formData.surface_campagne_ha || 0) || null,
          plantation_type_culture: formData.plantation_type_culture || "Palmier à huile",
          plantation_densite_plants: 143,
          plantation_date_activation: formData.plantation_date_activation || null,
          statut: "a_valider",
          district_id: formData.district_id || null,
          region_id: formData.region_id || null,
          departement_id: formData.departement_id || null,
          sous_prefecture_id: formData.sous_prefecture_id || null,
          village_id: formData.village_id || null,
          village: formData.village || null,
          localisation_gps_lat: gpsLat,
          localisation_gps_lng: gpsLng,
          duree_convention: 30,
          date_convention: formData.date_signature_convention || null,
          notes: formData.notes || null,
          created_by: currentUser.id,
          updated_by: user.id,
        });
        if (parcelleError) throw parcelleError;
        parcelleId = parcelle?.id || null;
      }

      const conventionPayload = {
        proprietaire_id: proprietaire.id,
        parcelle_id: parcelleId,
        sous_prefecture_id: formData.sous_prefecture_id || null,
        type_convention: typeConvention,
        duree_ans: 30,
        date_signature: formData.date_signature_convention || null,
        date_debut: formData.date_signature_convention || null,
        surface_totale_ha: surfaceTotale || 0,
        surface_campagne_ha: Number(formData.surface_campagne_ha || 0) || null,
        part_proprietaire_pct: ownerPct,
        part_agricapital_pct: agriPct,
        nombre_lots_agricapital: nombreLots,
        part_proprietaire_ha: partProprietaireHa,
        part_agricapital_ha: partAgriHa,
        caution_par_ha: typeConvention === "plante_partage" ? 25000 : 0,
        caution_totale: cautionTotale,
        statut: "a_valider",
        notes: formData.notes || null,
        created_by: currentUser.id,
      };
      const { data: convention, error: conventionError } = await offlineInsert("conventions_foncieres", conventionPayload);
      if (conventionError || !convention) throw conventionError || new Error("La convention n’a pas été enregistrée.");
      const conventionRef: any = convention;
      if (parcelleId && conventionRef?.id) {
        const { error: linkConventionError } = await offlineUpdate("parcelles", parcelleId, {
          convention_id: conventionRef.id,
          updated_by: currentUser.id,
        });
        if (linkConventionError) throw linkConventionError;
      }

      const documents = applicableAnnexes.map((a) => ({
        proprietaire_id: proprietaire.id,
        parcelle_id: parcelleId,
        type_document: a.field,
        designation: a.label,
        statut: annexStatuses[a.field],
        fichier_url: annexUploads[a.field],
        uploaded_by: annexUploads[a.field] ? user.id : null,
        notes: conventionRef?.id ? `Convention ${conventionRef.reference || conventionRef.id}` : null,
      }));
      for (const document of documents) {
        const { error: docsError } = await offlineInsert("documents_convention", document);
        if (docsError) throw docsError;
      }
      if (conventionSignedUrl) {
        const { error: conventionDocumentError } = await offlineInsert("documents_convention", {
          proprietaire_id: proprietaire.id,
          parcelle_id: parcelleId,
          type_document: "convention_signee",
          designation: "Convention de mise en valeur agricole signée",
          statut: "joint",
          fichier_url: conventionSignedUrl,
          uploaded_by: user.id,
          notes: conventionRef?.id ? `Convention ${conventionRef.reference || conventionRef.id}` : null,
        });
        if (conventionDocumentError) throw conventionDocumentError;
      }
      if (conversionLeadId) {
        const { error: leadUpdateError } = await offlineUpdate("leads", conversionLeadId, {
          statut: "converti", etape_pipeline: "converti",
          converti_at: new Date().toISOString(), proprietaire_id: proprietaire.id,
        });
        if (leadUpdateError) throw leadUpdateError;
      }
      if (conversionProspectId) {
        const { error: prospectUpdateError } = await offlineUpdate("prospects", conversionProspectId, {
          statut: "converti", proprietaire_id: proprietaire.id, updated_at: new Date().toISOString(),
        });
        if (prospectUpdateError) throw prospectUpdateError;
      }
      toast({
        title: isOnline ? "Succès" : "Enregistré hors ligne",
        description: isOnline
          ? `Dossier ${proprietaire.id_unique || proprietaire.id} enregistré et soumis à validation.`
          : "Dossier foncier enregistré localement ; la soumission à validation sera synchronisée dès le retour du réseau.",
      });
      setIsFormOpen(false);
      resetForm();
      fetchData();
    } catch (e: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(e) });
    } finally { setUploading(false); }
  };

  const resetForm = () => {
    setFormData({
      type_proprietaire: "personne_physique", civilite: "", nom: "", prenoms: "",
      date_naissance: "", lieu_naissance: "", nom_pere: "", nom_mere: "",
      denomination_sociale: "", numero_enregistrement: "", nombre_membres: "", nom_representant: "",
      telephone: "", telephone_indicatif: "", telephone_local: "", telephone_secondaire: "", telephone_secondaire_indicatif: "", telephone_secondaire_local: "", telephone_principal_whatsapp: false, telephone_secondaire_whatsapp: false, whatsapp: "", whatsapp_indicatif: "", whatsapp_local: "", email: "", type_piece: "", numero_piece: "",
      date_delivrance_piece: "", lieu_residence: "", district_id: "", region_id: "",
      departement_id: "", sous_prefecture_id: "", village_id: "", village: "", localite: "",
      surface_totale_declaree_ha: "", coordonnees_gps: "", date_signature_convention: "",
      type_convention: "plante_partage", part_agricapital_pct: "50", nombre_lots_agricapital: "",
      statut_foncier: "coutumier", reference_cadastrale: "",
      limites_nord: "", limites_sud: "", limites_est: "", limites_ouest: "",
      servitudes: "", croquis_joint: false,
      plantation_partagee_activee: true, plantation_surface_cible_ha: "",
      plantation_type_culture: "Palmier à huile", plantation_densite_plants: "143", plantation_date_activation: "",
      co_titulaire_type: "cotitulaire", co_titulaire_nom: "", co_titulaire_lien: "", co_titulaire_piece: "", co_titulaire_numero_piece: "", co_titulaire_telephone: "", co_titulaire_telephone_indicatif: "", co_titulaire_telephone_local: "",
      notes: "",
    });
    setFiles({ photo_profil: null, cni_recto: null, cni_verso: null, convention_signee: null });
    setAnnexStatuses(createInitialAnnexStatuses());
    setEditingOwner(null);
    setOwnerReadOnly(false);
    setActiveFormTab("identite");
  };

  const archivedParcelIds = new Set(parcelles.filter((parcel: any) => Boolean(parcel.archived_at)).map((parcel: any) => String(parcel.id)));
  const activeConventions = conventions.filter(c => String(c.statut || "").toLowerCase() === "active" && !archivedParcelIds.has(String(c.parcelle_id || "")));
  const surfaceConventionnee = activeConventions.reduce((sum, c) => sum + Math.max(0, Number(c.surface_totale_ha || 0)), 0);
  const partAgriCapital = activeConventions.reduce((sum, c) => sum + Math.max(0, Number(c.part_agricapital_ha || 0)), 0);
  const ownerById = new Map(proprietaires.map((owner: any) => [String(owner.id), owner]));
  const conventionByParcelId = new Map(conventions.map((convention: any) => [String(convention.parcelle_id), convention]));
  const conventionParcelIds = new Set(conventions.map((convention: any) => String(convention.parcelle_id || "")).filter(Boolean));
  const filteredParcelles = parcelles.filter((parcel: any) =>
    conventionParcelIds.has(String(parcel.id)) &&
    (showArchived ? Boolean(parcel.archived_at) : !parcel.archived_at) &&
    (!pendingOnly || ownerById.get(String(parcel.proprietaire_id))?.validation_statut === "a_valider") &&
    [parcel.id_unique, parcel.nom, parcel.village, parcel.notes, displayOwnerName(ownerById.get(String(parcel.proprietaire_id)) || {})]
      .some((value) => String(value || "").toLowerCase().includes(searchTerm.toLowerCase()))
  );
  const openLitigationParcelIds = new Set(litiges.filter((item: any) => item.statut === "ouvert").map((item: any) => String(item.parcelle_id)));
  const parcelCount = new Set(activeConventions.map((convention: any) => String(convention.parcelle_id || "")).filter(Boolean)).size;
  const ownerPossessionHa = activeConventions.reduce((sum, convention) => sum + Math.max(0, Number(convention.part_proprietaire_ha || 0)), 0);
  const litigationParcelCount = openLitigationParcelIds.size;

  const archiveParcel = async (parcel: any) => {
    const { error } = await (supabase as any).from("parcelles").update({
      archived_at: new Date().toISOString(), archived_by: user?.id || null,
      archive_reason: "Archivage depuis la gestion des conventions foncières", updated_at: new Date().toISOString(),
    }).eq("id", parcel.id);
    if (error) { toast({ variant: "destructive", title: "Archivage impossible", description: getSafeErrorMessage(error) }); return; }
    toast({ title: "Parcelle archivée", description: parcel.id_unique || parcel.nom || "Dossier foncier" });
    await fetchData();
  };

  const restoreParcel = async (parcel: any) => {
    const { error } = await (supabase as any).from("parcelles").update({
      archived_at: null, archived_by: null, archive_reason: null, updated_at: new Date().toISOString(),
    }).eq("id", parcel.id);
    if (error) { toast({ variant: "destructive", title: "Restauration impossible", description: getSafeErrorMessage(error) }); return; }
    toast({ title: "Parcelle restaurée", description: parcel.id_unique || parcel.nom || "Dossier foncier" });
    await fetchData();
  };

  const openLitigationDialog = (parcel: any) => {
    setSelectedParcel(parcel); setLitigeMotif(""); setLitigeDescription(""); setLitigeFiles([]); setLitigeOpen(true);
  };

  const submitLitigation = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!selectedParcel || litigeMotif.trim().length < 3) return;
    setSavingLitige(true);
    try {
      const documents = await Promise.all(litigeFiles.map(async (file) => {
        const ownerId = String(selectedParcel.proprietaire_id || "");
        if (!ownerId) throw new Error("La parcelle doit être rattachée à un propriétaire pour joindre des pièces.");
        const uploaded = await uploadToStorage("documents-fonciers", file, `proprietaires/${ownerId}/parcelles/${selectedParcel.id}/litiges`);
        if (!uploaded?.path) throw new Error(`Échec du dépôt de ${file.name}`);
        return { name: file.name, path: uploaded.path, mimeType: file.type, size: file.size };
      }));
      const { error } = await (supabase as any).from("foncier_parcelle_litiges").insert({
        parcelle_id: selectedParcel.id, convention_id: conventionByParcelId.get(String(selectedParcel.id))?.id || selectedParcel.convention_id || null,
        motif: litigeMotif.trim(), description: litigeDescription.trim() || null, documents, created_by: user?.id,
      });
      if (error) throw error;
      toast({ title: "Litige enregistré", description: "La déclaration est rattachée à la parcelle." });
      setLitigeOpen(false); setSelectedParcel(null); await fetchData();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Déclaration impossible", description: getSafeErrorMessage(error) });
    } finally { setSavingLitige(false); }
  };

  const update = (field: string, value: any) => setFormData(f => ({ ...f, [field]: value }));
  const updateFormPhone = (v: any, field: string) => setFormData(f => ({ ...f, [field]: v.internationalValue, [field+"_indicatif"]: v.callingCode, [field+"_local"]: v.localValue }));

  const formSteps = [
    { value: "identite", label: "Identité et contacts", short: "Identité" },
    { value: "localisation", label: "Localisation", short: "Localisation" },
    { value: "parcelle", label: "Parcelle et convention", short: "Parcelle" },
    { value: "parties", label: "Signataires", short: "Signataires" },
    { value: "documents", label: "Documents et validation", short: "Documents" },
  ];
  const activeStepIndex = Math.max(0, formSteps.findIndex(step => step.value === activeFormTab));
  const validateCurrentStep = () => {
    if (activeFormTab === "identite") {
      const type = formData.type_proprietaire;
      const identityMissing =
        (type === "personne_physique" && (!formData.civilite || !String(formData.nom || "").trim())) ||
        (type === "personne_morale" && (!String(formData.denomination_sociale || "").trim() || !String(formData.nom_representant || "").trim())) ||
        (type === "famille_groupement" && (!String(formData.nom || "").trim() || !String(formData.nom_representant || "").trim()));
      if (identityMissing) {
        toast({ variant: "destructive", title: "Identité incomplète", description: "Complétez les champs obligatoires du type de propriétaire sélectionné." });
        return false;
      }
      if (!String(formData.telephone || "").trim()) {
        toast({ variant: "destructive", title: "Téléphone obligatoire", description: "Renseignez le numéro de téléphone du propriétaire avant de continuer." });
        return false;
      }
    }
    if (activeFormTab === "parcelle" && (!formData.surface_totale_declaree_ha || Number(formData.surface_totale_declaree_ha) <= 0)) {
      toast({ variant: "destructive", title: "Superficie obligatoire", description: "Renseignez une superficie supérieure à zéro hectare." });
      return false;
    }
    return true;
  };
  const goToNextFormStep = () => {
    if (!validateCurrentStep()) return;
    const nextStep = formSteps[activeStepIndex + 1];
    if (nextStep) setActiveFormTab(nextStep.value);
  };
  const goToPreviousFormStep = () => {
    const previousStep = formSteps[activeStepIndex - 1];
    if (previousStep) setActiveFormTab(previousStep.value);
  };

  return (
    <ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PROPRIETAIRES}>
      <MainLayout>
        {isFoncierRole && user?.id && <><FoncierLeadDialog open={foncierLeadOpen} onOpenChange={setFoncierLeadOpen} userId={user.id} onCreated={() => { void fetchData(); }} /><FoncierMobilizerReferralDialog open={mobilizerReferralOpen} onOpenChange={setMobilizerReferralOpen} userId={user.id} /></>}
        <div className="space-y-6">
          <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
            <div>
              <h1 className="text-2xl sm:text-3xl font-bold">Conventions foncières</h1>
            </div>
            <div className="flex w-full flex-row items-stretch gap-1.5 sm:w-auto sm:items-center sm:justify-end">
            {isFoncierRole && <div className="flex min-w-0 flex-1 items-stretch gap-1.5 sm:flex-none sm:gap-2"><Button type="button" className="min-w-0 px-1.5 text-[10px] leading-tight sm:px-3 sm:text-sm" onClick={() => setFoncierLeadOpen(true)}><Plus className="mr-1 h-3.5 w-3.5 shrink-0 sm:mr-2 sm:h-4 sm:w-4" /><span className="truncate">Lead foncier</span></Button><Button type="button" variant="outline" className="min-w-0 px-1.5 text-[10px] leading-tight sm:px-3 sm:text-sm" onClick={() => setMobilizerReferralOpen(true)}><span className="truncate">Recommander</span></Button></div>}
            <div className="flex min-w-0 flex-1 items-stretch gap-1.5 sm:flex-none">
            <Dialog open={isFormOpen} onOpenChange={(open) => { setIsFormOpen(open); if (!open) { resetForm(); setEditingOwner(null); setOwnerReadOnly(false); } }}>
              {canCreateProprietaire && <DialogTrigger asChild>
                <Button className="h-10 min-h-10 w-full min-w-0 flex-1 justify-center whitespace-nowrap px-2 text-xs sm:min-w-[8rem] sm:px-4 sm:text-sm" onClick={() => { resetForm(); setEditingOwner(null); setOwnerReadOnly(false); setActiveFormTab("identite"); }}><Plus className="mr-1 h-3.5 w-3.5 shrink-0 sm:mr-2 sm:h-4 sm:w-4" /><span>Convention</span></Button>
              </DialogTrigger>}
              <DialogContent className="max-w-3xl max-h-[90vh] overflow-y-auto">
                <DialogHeader>
                  <DialogTitle>Convention de mise en valeur agricole — Identification du propriétaire</DialogTitle>
                </DialogHeader>
                <form onSubmit={handleSubmit} noValidate className="space-y-6">
                  <div className="space-y-3">
                    <div className="flex items-center justify-between gap-3">
                      <div>
                        <p className="text-xs text-muted-foreground">Étape {activeStepIndex + 1} sur {formSteps.length}</p>
                        <h3 className="text-base font-semibold">{formSteps[activeStepIndex]?.label}</h3>
                      </div>
                      <span className="text-xs font-medium text-muted-foreground">{Math.round(((activeStepIndex + 1) / formSteps.length) * 100)} %</span>
                    </div>
                    <div className="h-1.5 overflow-hidden rounded-full bg-muted" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(((activeStepIndex + 1) / formSteps.length) * 100)}>
                      <div className="h-full rounded-full bg-primary transition-all" style={{ width: `${((activeStepIndex + 1) / formSteps.length) * 100}%` }} />
                    </div>
                  </div>
                  <Tabs value={activeFormTab} onValueChange={setActiveFormTab} className="space-y-4">
                    <TabsList className="flex h-auto w-full justify-start gap-2 overflow-x-auto rounded-xl bg-muted/70 p-1">
                      {formSteps.map((step, index) => (
                        <TabsTrigger type="button" key={step.value} value={step.value} onClick={() => setActiveFormTab(step.value)} className="min-w-0 shrink-0 rounded-lg px-3 py-2 text-xs sm:text-sm">
                          <span className="mr-1.5 inline-flex h-5 w-5 items-center justify-center rounded-full border text-[10px]">{index + 1}</span>
                          <span>{step.short}</span>
                        </TabsTrigger>
                      ))}
                    </TabsList>
                    <fieldset disabled={ownerReadOnly} className="contents">
                    {/* TAB 1: IDENTITÉ */}
                    <TabsContent value="identite" className="space-y-4">
                      <div className="space-y-2">
                        <Label className="font-semibold">Type de propriétaire *</Label>
                        <Select value={formData.type_proprietaire} onValueChange={v => update('type_proprietaire', v)}>
                          <SelectTrigger><SelectValue /></SelectTrigger>
                          <SelectContent>
                            <SelectItem value="personne_physique">☐ Personne physique</SelectItem>
                            <SelectItem value="personne_morale">☐ Personne morale</SelectItem>
                            <SelectItem value="famille_groupement">☐ Famille / Groupement</SelectItem>
                          </SelectContent>
                        </Select>
                      </div>

                      {formData.type_proprietaire === 'personne_physique' && (
                        <>
                          <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                            <div className="space-y-2">
                              <Label>Civilité *</Label>
                              <Select value={formData.civilite} onValueChange={v => update('civilite', v)}>
                                <SelectTrigger><SelectValue placeholder="..." /></SelectTrigger>
                                <SelectContent>
                                  <SelectItem value="M">M.</SelectItem>
                                  <SelectItem value="Mme">Mme</SelectItem>
                                  <SelectItem value="Mlle">Mlle</SelectItem>
                                </SelectContent>
                              </Select>
                            </div>
                            <div className="space-y-2">
                              <Label>Nom *</Label>
                              <Input value={formData.nom} onChange={e => update('nom', e.target.value)} required />
                            </div>
                            <div className="space-y-2">
                              <Label>Prénom</Label>
                              <Input value={formData.prenoms} onChange={e => update('prenoms', e.target.value)} />
                            </div>
                          </div>
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                            <div className="space-y-2">
                              <Label>Nom & Prénom(s) du père</Label>
                              <Input value={formData.nom_pere} onChange={e => update('nom_pere', e.target.value)} />
                            </div>
                            <div className="space-y-2">
                              <Label>Nom & Prénom(s) de la mère</Label>
                              <Input value={formData.nom_mere} onChange={e => update('nom_mere', e.target.value)} />
                            </div>
                          </div>
                          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                            <div className="space-y-2">
                              <Label>Né(e) le</Label>
                              <Input type="date" value={formData.date_naissance} onChange={e => update('date_naissance', e.target.value)} />
                            </div>
                            <div className="space-y-2">
                              <Label>Lieu de naissance</Label>
                              <Input value={formData.lieu_naissance} onChange={e => update('lieu_naissance', e.target.value)} />
                            </div>
                          </div>
                        </>
                      )}

                      {formData.type_proprietaire === 'personne_morale' && (
                        <>
                          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                            <div className="space-y-2">
                              <Label>Dénomination sociale *</Label>
                              <Input value={formData.denomination_sociale} onChange={e => update('denomination_sociale', e.target.value)} required />
                            </div>
                            <div className="space-y-2">
                              <Label>N° d'enregistrement</Label>
                              <Input value={formData.numero_enregistrement} onChange={e => update('numero_enregistrement', e.target.value)} />
                            </div>
                          </div>
                          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                            <div className="space-y-2">
                              <Label>Nom & Prénom(s) du représentant *</Label>
                              <Input value={formData.nom_representant} onChange={e => update('nom_representant', e.target.value)} required />
                            </div>
                            <div className="space-y-2">
                              <Label>Né(e) le</Label>
                              <Input type="date" value={formData.date_naissance} onChange={e => update('date_naissance', e.target.value)} />
                            </div>
                          </div>
                        </>
                      )}

                      {formData.type_proprietaire === 'famille_groupement' && (
                        <>
                          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                            <div className="space-y-2">
                              <Label>Nom référentiel *</Label>
                              <Input value={formData.nom} onChange={e => update('nom', e.target.value)} required />
                            </div>
                            <div className="space-y-2">
                              <Label>Nombre de membres</Label>
                              <Input type="number" value={formData.nombre_membres} onChange={e => update('nombre_membres', e.target.value)} />
                            </div>
                          </div>
                          <div className="space-y-2">
                            <Label>Nom & Prénom(s) du représentant *</Label>
                            <Input value={formData.nom_representant} onChange={e => update('nom_representant', e.target.value)} required />
                          </div>
                        </>
                      )}

                      {/* Common fields: contact + pièce d'identité */}
                      <div className="border-t pt-4">
                        <h4 className="font-semibold mb-3">Contact & Pièce d'identité</h4>
                        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                          <div className="space-y-2"><CountryPhoneInput label="Téléphone principal" required countryCode={formData.telephone_indicatif||undefined} localValue={formData.telephone_local||formData.telephone||""} onChange={v=>updateFormPhone(v,"telephone")}/><label className="flex items-center gap-2 text-xs"><Checkbox checked={!!formData.telephone_principal_whatsapp} onCheckedChange={v=>{update("telephone_principal_whatsapp",v===true);if(v===true)update("telephone_secondaire_whatsapp",false);}}/>Dispose d'un compte WhatsApp !</label></div>
                          <div className="space-y-2"><CountryPhoneInput label="Téléphone secondaire" countryCode={formData.telephone_secondaire_indicatif||undefined} localValue={formData.telephone_secondaire_local||formData.telephone_secondaire||""} onChange={v=>updateFormPhone(v,"telephone_secondaire")}/><label className="flex items-center gap-2 text-xs"><Checkbox checked={!!formData.telephone_secondaire_whatsapp} onCheckedChange={v=>{update("telephone_secondaire_whatsapp",v===true);if(v===true)update("telephone_principal_whatsapp",false);}}/>Dispose d'un compte WhatsApp !</label></div>
                          
                          <div className="space-y-2">
                            <Label>Email</Label>
                            <Input type="email" value={formData.email} onChange={e => update('email', e.target.value)} />
                          </div>
                          <div className="space-y-2">

                          </div>
                          <div className="space-y-2">
                            <Label>Lieu de résidence</Label>
                            <Input value={formData.lieu_residence} onChange={e => update('lieu_residence', e.target.value)} placeholder="Lieu de résidence" />
                          </div>
                        </div>
                        <div className="grid grid-cols-1 md:grid-cols-3 gap-4 mt-4">
                          <div className="space-y-2">
                            <Label>Nature pièce d'identité</Label>
                            <PieceTypeSelect value={formData.type_piece} onChange={v=>update("type_piece",v)}/>
                          </div>
                          <div className="space-y-2">
                            <Label>N° Pièce d'identité</Label>
                            <Input value={formData.numero_piece} onChange={e => update('numero_piece', e.target.value)} />
                          </div>
                          <div className="space-y-2">
                            <Label>Date délivrance</Label>
                            <Input type="date" value={formData.date_delivrance_piece} onChange={e => update('date_delivrance_piece', e.target.value)} />
                          </div>
                        </div>
                      </div>
                    </TabsContent>

                    {/* TAB 2: LOCALISATION */}
                    <TabsContent value="localisation" className="space-y-4">
                      <h4 className="font-semibold">Localisation géographique</h4>
                      <GeographieCascade districtId={formData.district_id} regionId={formData.region_id} departementId={formData.departement_id} sousPrefectureId={formData.sous_prefecture_id} villageId={formData.village_id} required onChange={(g)=>setFormData((x:any)=>({...x,...(Object.prototype.hasOwnProperty.call(g,"districtId")?{district_id:g.districtId||""}:{}),...(Object.prototype.hasOwnProperty.call(g,"regionId")?{region_id:g.regionId||""}:{}),...(Object.prototype.hasOwnProperty.call(g,"departementId")?{departement_id:g.departementId||""}:{}),...(Object.prototype.hasOwnProperty.call(g,"sousPrefectureId")?{sous_prefecture_id:g.sousPrefectureId||""}:{}),...(Object.prototype.hasOwnProperty.call(g,"villageId")?{village_id:g.villageId||""}:{}),...(Object.prototype.hasOwnProperty.call(g,"villageName")?{village:g.villageName??x.village}:{})}))}/></TabsContent>

                    {/* TAB 3: PARCELLE */}
                    <TabsContent value="parcelle" className="space-y-4">
                      <h4 className="font-semibold">Description de la parcelle (Section II Convention)</h4>
                      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                        <div className="space-y-2">
                          <Label>Type de convention *</Label>
                          <Select value={formData.type_convention} onValueChange={v => update('type_convention', v)}>
                            <SelectTrigger><SelectValue /></SelectTrigger>
                            <SelectContent>
                              <SelectItem value="plante_partage">Convention de mise en valeur agricole</SelectItem>
                              {editingOwner && formData.type_convention === "achat" && <SelectItem value="achat">Achat — dossier historique</SelectItem>}
                            </SelectContent>
                          </Select>
                        </div>
                        <div className="space-y-2">
                          <Label>Superficie totale de la parcelle (ha) *</Label>
                          <Input type="number" min="0.01" step="any" value={formData.surface_totale_declaree_ha} onChange={e => update('surface_totale_declaree_ha', e.target.value)} required />
                        </div>
                        {formData.type_convention !== "achat" && <div className="space-y-2">
                          <Label>Superficie de la campagne de mise en valeur (ha) *</Label>
                          <Input type="number" min="0.01" step="any" max={formData.surface_totale_declaree_ha || undefined} value={formData.surface_campagne_ha || ""} onChange={e => update('surface_campagne_ha', e.target.value)} required />
                          <p className="text-xs text-muted-foreground">La superficie de la campagne ne peut pas dépasser celle de la parcelle.</p>
                        </div>}
                        <div className="space-y-2">
                          <Label>Part AgriCapital (%)</Label>
                          <Input type="number" min="0" max="100" step="1" disabled value={formData.type_convention === "achat" ? "100" : "50"} />
                        </div>
                        <div className="space-y-2">
                          <Label>Lots AgriCapital (1 lot = 1 ha)</Label>
                          <Input type="number" min="0" step="0.01" disabled value={formData.surface_totale_declaree_ha ? (Number(formData.surface_totale_declaree_ha) * (formData.type_convention === "achat" ? 1 : 0.5)).toFixed(2) : "0"} />
                          <p className="text-xs text-muted-foreground">Calcul automatique selon la part contractuelle, fractions comprises.</p>
                        </div>
                        <div className="space-y-2">
                          <Label>Date de signature convention</Label>
                          <Input type="date" value={formData.date_signature_convention} onChange={e => update('date_signature_convention', e.target.value)} />
                        </div>
                        <div className="space-y-2">
                          <Label>Statut foncier</Label>
                          <Select value={formData.statut_foncier} onValueChange={v => update('statut_foncier', v)}>
                            <SelectTrigger><SelectValue /></SelectTrigger>
                            <SelectContent>
                              <SelectItem value="certifie">Certifié</SelectItem>
                              <SelectItem value="titre">Titré</SelectItem>
                              <SelectItem value="coutumier">Coutumier</SelectItem>
                              <SelectItem value="autre">Autre</SelectItem>
                            </SelectContent>
                          </Select>
                        </div>
                        <div className="space-y-2">
                          <Label>Réf. cadastrale / IDUFCI</Label>
                          <Input value={formData.reference_cadastrale} onChange={e => update('reference_cadastrale', e.target.value)} />
                        </div>
                        <div className="space-y-2 md:col-span-2">
                          <Label>Coordonnées GPS (si disponibles)</Label>
                          <Input value={formData.coordonnees_gps} onChange={e => update('coordonnees_gps', e.target.value)} placeholder="Ex: 6.8891, -6.4502 ou polygone GPS" />
                        </div>
                      </div>
                      {formData.surface_totale_declaree_ha && parseFloat(formData.surface_totale_declaree_ha) > 0 && (() => {
                        const total = parseFloat(formData.surface_totale_declaree_ha);
                        const agriPct = formData.type_convention === "achat" ? 100 : 50;
                        const ownerPct = 100 - agriPct;
                        const agriHa = total * agriPct / 100;
                        const ownerHa = total * ownerPct / 100;
                        const lots = agriHa;
                        return <div className="p-3 rounded-md bg-primary/10 text-sm space-y-1">
                          <p>Part propriétaire : <strong>{ownerHa.toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha</strong> ({ownerPct}%)</p>
                          <p>Part AgriCapital : <strong>{agriHa.toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha</strong> ({agriPct}%)</p>
                          <p>Lots AgriCapital : <strong>{lots.toLocaleString("fr-FR", { maximumFractionDigits: 2 })}</strong> lot(s) équivalent(s)</p>
                          {formData.type_convention === "plante_partage" && <p>Caution foncière (25 000 FCFA × portion du Propriétaire) : <strong>{(ownerHa * 25000).toLocaleString('fr-FR')} FCFA</strong></p>}
                        </div>;
                      })()}
                      <h4 className="font-semibold mt-4">Limites de la parcelle</h4>
                      <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                        <div className="space-y-2">
                          <Label>Limites Nord</Label>
                          <Input value={formData.limites_nord} onChange={e => update('limites_nord', e.target.value)} />
                        </div>
                        <div className="space-y-2">
                          <Label>Limites Sud</Label>
                          <Input value={formData.limites_sud} onChange={e => update('limites_sud', e.target.value)} />
                        </div>
                        <div className="space-y-2">
                          <Label>Limites Est</Label>
                          <Input value={formData.limites_est} onChange={e => update('limites_est', e.target.value)} />
                        </div>
                        <div className="space-y-2">
                          <Label>Limites Ouest</Label>
                          <Input value={formData.limites_ouest} onChange={e => update('limites_ouest', e.target.value)} />
                        </div>
                      </div>
                      <div className="space-y-2">
                        <Label>Servitudes ou restrictions éventuelles</Label>
                        <Textarea value={formData.servitudes} onChange={e => update('servitudes', e.target.value)} rows={2} />
                      </div>
                      <div className="space-y-2">
                        <Label>Notes</Label>
                        <Textarea value={formData.notes} onChange={e => update('notes', e.target.value)} rows={2} />
                      </div>

                    </TabsContent>

                    {/* TAB 4: DOCUMENTS (Annexes Convention) */}
                    <TabsContent value="parties" className="space-y-4">
                      <h4 className="font-semibold">Signataire complémentaire</h4>
                      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                        <div className="space-y-2">
                          <Label>Qualité du signataire</Label>
                          <Select value={formData.co_titulaire_type || "cotitulaire"} onValueChange={v => update("co_titulaire_type", v)}>
                            <SelectTrigger><SelectValue /></SelectTrigger>
                            <SelectContent>
                              <SelectItem value="cotitulaire">Co-titulaire</SelectItem>
                              <SelectItem value="mandataire">Mandataire</SelectItem>
                            </SelectContent>
                          </Select>
                        </div>
                        <div className="space-y-2">
                          <Label>{formData.co_titulaire_type === "mandataire" ? "Nom du mandataire" : "Nom du co-titulaire"}</Label>
                          <Input value={formData.co_titulaire_nom || ""} onChange={e => update("co_titulaire_nom", e.target.value)} />
                        </div>
                        {formData.co_titulaire_type !== "mandataire" && (
                          <div className="space-y-2">
                            <Label>Lien avec le propriétaire</Label>
                            <RelationshipSelect value={formData.co_titulaire_lien || ""} onChange={v => update("co_titulaire_lien", v)} />
                          </div>
                        )}
                        <div className="space-y-2">
                          <Label>{formData.co_titulaire_type === "mandataire" ? "Type de pièce du mandataire" : "Type de pièce du co-titulaire"}</Label>
                          <PieceTypeSelect value={formData.co_titulaire_piece || ""} onChange={v => update("co_titulaire_piece", v)} />
                        </div>
                        <div className="space-y-2">
                          <Label>Numéro de pièce</Label>
                          <Input value={formData.co_titulaire_numero_piece || ""} onChange={e => update("co_titulaire_numero_piece", e.target.value)} />
                        </div>
                        <CountryPhoneInput
                          label={formData.co_titulaire_type === "mandataire" ? "Téléphone principal du mandataire" : "Téléphone principal du co-titulaire"}
                          countryCode={formData.co_titulaire_telephone_indicatif || undefined}
                          localValue={formData.co_titulaire_telephone_local || formData.co_titulaire_telephone || ""}
                          onChange={v => updateFormPhone(v, "co_titulaire_telephone")}
                        />
                      </div>
                    </TabsContent>

                    <TabsContent value="documents" className="space-y-4">
                      <h4 className="font-semibold">Documents d'identité et convention</h4>
                      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4">
                        <FileUploadVisual label="Photo de profil" field="photo_profil" accept="image/*" currentFile={files.photo_profil||null} existingPreview={formData.photo_profil_url || ""} onFileChange={(_,f)=>setFiles(x=>({...x,photo_profil:f}))}/>
                        <FileUploadVisual label="CNI / Pièce (Recto)" field="cni_recto" accept="image/*,.pdf" currentFile={files.cni_recto||null} existingPreview={formData.fichier_piece_recto_url || ""} onFileChange={(_,f)=>setFiles(x=>({...x,cni_recto:f}))} onIdentityNumberDetected={n=>update("numero_piece",n)} identityDocumentType={formData.type_piece}/>
                        <FileUploadVisual label="CNI / Pièce (Verso)" field="cni_verso" accept="image/*,.pdf" currentFile={files.cni_verso||null} existingPreview={formData.fichier_piece_verso_url || ""} onFileChange={(_,f)=>setFiles(x=>({...x,cni_verso:f}))}/>
                        <FileUploadVisual label="Convention de mise en valeur signée" field="convention_signee" accept="application/pdf,image/*" currentFile={files.convention_signee||null} existingPreview={formData.convention_signee_url || ""} onFileChange={(_,f)=>setFiles(x=>({...x,convention_signee:f}))}/>
                      </div>

                      <h4 className="font-semibold mt-4 flex items-center gap-2"><FileText className="h-4 w-4" /> Annexes de la Convention</h4>
                      
                      <div className="space-y-3 text-sm">
                        {ANNEXES_CONVENTION.filter((annexe:any) => !annexe.when || (annexe.when === "famille_groupement" && formData.type_proprietaire === "famille_groupement") || (annexe.when === "mandataire" && formData.co_titulaire_type === "mandataire")).map((annexe, index) => {
                          const isJoint = annexStatuses[annexe.field] === "joint";
                          return (
                            <div key={annexe.field} className="rounded-md border p-3 space-y-3">
                              <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                                <div className="flex items-center gap-2">
                                  <Badge variant="outline">Annexe {Number(annexe.label.match(/^Annexe (\d+)/)?.[1] || index + 1)}</Badge>
                                  <span>{annexe.label.replace(/^Annexe \d+ — /, "")}{annexe.obligatoire ? " *" : ""}</span>
                                </div>
                                <div className="flex items-center gap-4">
                                  <Label className="flex items-center gap-2 text-xs font-normal">
                                    <Checkbox checked={isJoint} onCheckedChange={(checked) => setAnnexStatuses(s => ({ ...s, [annexe.field]: checked ? "joint" : "a_fournir" }))} />
                                    Joint
                                  </Label>
                                  <Label className="flex items-center gap-2 text-xs font-normal">
                                    <Checkbox checked={!isJoint} onCheckedChange={(checked) => checked && setAnnexStatuses(s => ({ ...s, [annexe.field]: "a_fournir" }))} />
                                    À fournir
                                  </Label>
                                </div>
                              </div>
                              {isJoint && (
                                <FileUploadVisual label="Fichier" field={annexe.field} accept="image/*,.pdf" required currentFile={files[annexe.field]||null} existingPreview={formData[annexe.field+"_url"]||""} onFileChange={(_,f)=>setFiles(x=>({...x,[annexe.field]:f}))}/>
                              )}
                              {files[annexe.field] && <p className="text-xs text-muted-foreground">Fichier sélectionné: {files[annexe.field]?.name}</p>}
                            </div>
                          );
                        })}
                      </div>
                    </TabsContent>
                    </fieldset>
                  </Tabs>

                  <div className="flex flex-col-reverse gap-3 border-t pt-4 sm:flex-row sm:items-center sm:justify-between">
                    {ownerReadOnly ? (
                      <div className="flex w-full justify-end gap-2">
                        <Button type="button" variant="outline" onClick={() => { setIsFormOpen(false); resetForm(); }}>Fermer</Button>
                        {canEditProprietaire && <Button type="button" onClick={() => setOwnerReadOnly(false)}>Modifier</Button>}
                      </div>
                    ) : (
                      <>
                        <div className="flex flex-col-reverse gap-2 sm:flex-row">
                          <Button type="button" variant="outline" onClick={() => { setIsFormOpen(false); resetForm(); }}>Annuler</Button>
                          <Button type="button" variant="outline" onClick={goToPreviousFormStep} disabled={activeStepIndex === 0 || uploading}>Précédent</Button>
                        </div>
                        {activeStepIndex < formSteps.length - 1 ? (
                          <Button type="button" onClick={goToNextFormStep}>Suivant</Button>
                        ) : (
                          <Button type="submit" disabled={uploading || (editingOwner ? !canEditProprietaire : !canCreateProprietaire)}>{uploading ? "Enregistrement..." : editingOwner ? "Enregistrer les modifications" : "Enregistrer la convention"}</Button>
                        )}
                      </>
                    )}
                  </div>
                </form>
              </DialogContent>
            </Dialog>
            {canValidateOwners && <Button type="button" className="h-10 min-h-10 w-full min-w-0 flex-1 justify-center whitespace-nowrap px-2 text-xs sm:min-w-[8rem] sm:px-4 sm:text-sm" variant={pendingOnly ? "default" : "outline"} onClick={() => setPendingOnly(value => !value)}>
              {pendingOnly ? "Tous" : "À valider"}
            </Button>}
            </div>
            </div>
          </div>

          <div className="grid min-w-0 grid-cols-2 gap-2 sm:grid-cols-3 xl:grid-cols-6">
            {[
              { label: "Propriétaires", value: proprietaires.length, color: "text-sky-700", icon: Users },
              { label: "Parcelles", value: parcelCount, color: "text-amber-700", icon: Layers },
              { label: "Surface conv.", value: surfaceConventionnee.toLocaleString("fr-FR", { maximumFractionDigits: 2 }) + " ha", color: "text-violet-700", icon: MapPin },
              { label: "Part AgriCapital", value: partAgriCapital.toLocaleString("fr-FR", { maximumFractionDigits: 2 }) + " ha", color: "text-emerald-700", icon: FileText },
              { label: "Possession client", value: ownerPossessionHa.toLocaleString("fr-FR", { maximumFractionDigits: 2 }) + " ha", color: "text-blue-700", icon: Users },
              { label: "Parcelles litigieuses", value: litigationParcelCount, color: "text-rose-700", icon: Flag },
            ].map((item) => <Card key={item.label} className="min-w-0 border-border/80 shadow-sm"><CardContent className="flex min-w-0 items-center gap-2 p-2.5 sm:p-3">
              <div className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-lg bg-muted ${item.color}`}><item.icon className="h-4 w-4" /></div>
              <div className="min-w-0"><p className="truncate text-[10px] font-medium text-muted-foreground sm:text-xs">{item.label}</p><p className={`truncate text-base font-extrabold tabular-nums sm:text-lg ${item.color}`}>{item.value}</p></div>
            </CardContent></Card>)}
          </div>

          <div className="relative">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
            <Input placeholder="Rechercher par nom, ID ou téléphone..." value={searchTerm} onChange={e => setSearchTerm(e.target.value)} className="pl-10" />
          </div>

          <div className="space-y-3">
            <div className="flex min-w-0 flex-wrap items-center justify-between gap-2">
              <h2 className="text-sm font-bold">Parcelles et conventions</h2>
              <div className="flex items-center gap-2"><Badge variant="outline">{filteredParcelles.length} résultat(s)</Badge>
                <Button type="button" size="sm" variant={showArchived ? "default" : "outline"} onClick={() => setShowArchived(value => !value)}>
                  {showArchived ? <><RotateCcw className="mr-1 h-3.5 w-3.5" />Actives</> : <><Archive className="mr-1 h-3.5 w-3.5" />Archives</>}
                </Button>
              </div>
            </div>
            <div className="border rounded-lg overflow-x-auto">
              <Table searchable={false} className="responsive-data-table owners-table">
                <TableHeader><TableRow>
                  <TableHead>Parcelle</TableHead><TableHead>Propriétaire</TableHead><TableHead>Localisation</TableHead>
                  <TableHead>Surface</TableHead><TableHead>Statut</TableHead><TableHead>Situation</TableHead><TableHead className="text-right">Actions</TableHead>
                </TableRow></TableHeader>
                <TableBody>
                  {loading ? <TableRow><TableCell colSpan={7} className="py-8 text-center">Chargement...</TableCell></TableRow> :
                    filteredParcelles.length === 0 ? <TableRow><TableCell colSpan={7} className="py-8 text-center text-muted-foreground">{showArchived ? "Aucune parcelle archivée." : "Aucune parcelle active enregistrée."}</TableCell></TableRow> :
                    filteredParcelles.map((parcel: any) => {
                      const owner = ownerById.get(String(parcel.proprietaire_id));
                      const openDispute = litiges.filter((item: any) => item.parcelle_id === parcel.id && item.statut === "ouvert");
                      const location = [parcel.village, parcel.localite, owner?.regions?.nom, owner?.departements?.nom].filter(Boolean).join(" · ") || "—";
                      return <TableRow key={parcel.id} role="button" tabIndex={0} onClick={() => owner?.id && navigate(`/proprietaires-terres/${owner.id}`)} onKeyDown={(event) => { if (event.key === "Enter" && owner?.id) navigate(`/proprietaires-terres/${owner.id}`); }} className="cursor-pointer hover:bg-muted/50">
                        <TableCell className="whitespace-nowrap"><div className="font-semibold">{parcel.id_unique || parcel.nom || "Parcelle"}</div><div className="text-[10px] text-muted-foreground">{parcel.reference_convention || "Convention foncière"}</div></TableCell>
                        <TableCell className="whitespace-nowrap">{owner ? displayOwnerTableName(owner) : "Propriétaire non renseigné"}</TableCell>
                        <TableCell className="text-xs">{location}</TableCell>
                        <TableCell className="whitespace-nowrap font-semibold tabular-nums">{Number(parcel.surface_totale_ha || 0).toLocaleString("fr-FR", { maximumFractionDigits: 2 })} ha</TableCell>
                        <TableCell><Badge variant={parcel.archived_at ? "secondary" : "outline"}>{parcel.archived_at ? "Archivée" : parcel.statut || "Active"}</Badge></TableCell>
                        <TableCell>{openDispute.length ? <Badge variant="destructive">{openDispute.length} litige(s)</Badge> : <span className="text-xs text-muted-foreground">Aucun litige</span>}</TableCell>
                        <TableCell onClick={(event) => event.stopPropagation()} className="text-right">
                          <DropdownMenu>
                            <DropdownMenuTrigger asChild><Button type="button" variant="ghost" size="icon" aria-label={`Actions pour ${parcel.id_unique || parcel.nom || "la parcelle"}`}><MoreHorizontal className="h-4 w-4" /></Button></DropdownMenuTrigger>
                            <DropdownMenuContent align="end">
                              {canEditProprietaire && <DropdownMenuItem onSelect={() => openLitigationDialog(parcel)}><Flag className="mr-2 h-4 w-4" />Déclarer un litige</DropdownMenuItem>}
                              {canUpdateParcels && !parcel.archived_at && <DropdownMenuItem onSelect={() => void archiveParcel(parcel)}><Archive className="mr-2 h-4 w-4" />Archiver</DropdownMenuItem>}
                              {canUpdateParcels && parcel.archived_at && <DropdownMenuItem onSelect={() => void restoreParcel(parcel)}><RotateCcw className="mr-2 h-4 w-4" />Restaurer</DropdownMenuItem>}
                            </DropdownMenuContent>
                          </DropdownMenu>
                        </TableCell>
                      </TableRow>;
                    })}
                </TableBody>
              </Table>
            </div>
          </div>

          <Dialog open={litigeOpen} onOpenChange={(open) => { setLitigeOpen(open); if (!open) setSelectedParcel(null); }}>
            <DialogContent className="max-w-xl">
              <DialogHeader><DialogTitle>Déclarer un litige foncier</DialogTitle></DialogHeader>
              <form onSubmit={submitLitigation} className="space-y-4">
                <div className="rounded-lg bg-muted/50 p-3 text-sm"><p className="font-semibold">{selectedParcel?.id_unique || selectedParcel?.nom || "Parcelle sélectionnée"}</p><p className="text-xs text-muted-foreground">{selectedParcel ? Number(selectedParcel.surface_totale_ha || 0).toLocaleString("fr-FR", { maximumFractionDigits: 2 }) + " ha" : ""}</p></div>
                <div className="space-y-2"><Label htmlFor="litige-motif">Motif du litige</Label><Select value={litigeMotif} onValueChange={setLitigeMotif}><SelectTrigger id="litige-motif"><SelectValue placeholder="Choisir le motif" /></SelectTrigger><SelectContent>
                  <SelectItem value="Contestation de propriété">Contestation de propriété</SelectItem><SelectItem value="Limites ou superficie contestées">Limites ou superficie contestées</SelectItem><SelectItem value="Revendication par un tiers">Revendication par un tiers</SelectItem><SelectItem value="Conflit entre ayants droit">Conflit entre ayants droit</SelectItem><SelectItem value="Occupation ou empiètement">Occupation ou empiètement</SelectItem><SelectItem value="Document foncier contesté">Document foncier contesté</SelectItem><SelectItem value="Autre">Autre</SelectItem>
                </SelectContent></Select></div>
                <div className="space-y-2"><Label htmlFor="litige-description">Précisions et circonstances</Label><Textarea id="litige-description" value={litigeDescription} onChange={(event) => setLitigeDescription(event.target.value)} placeholder="Décrire les faits, les parties concernées et les démarches déjà engagées..." rows={4} /></div>
                <div className="space-y-2"><Label htmlFor="litige-documents">Documents justificatifs (facultatif)</Label><div className="rounded-lg border border-dashed p-3"><div className="mb-2 flex items-center gap-2 text-xs text-muted-foreground"><Paperclip className="h-4 w-4" />Joindre procès-verbal, courrier, plan ou autre justificatif</div><input id="litige-documents" type="file" multiple accept=".pdf,.jpg,.jpeg,.png,.webp,.doc,.docx" onChange={(event) => setLitigeFiles(Array.from(event.target.files || []))} className="block w-full text-xs" />{litigeFiles.length > 0 && <p className="mt-2 text-xs text-muted-foreground">{litigeFiles.length} fichier(s) sélectionné(s)</p>}</div></div>
                <div className="flex justify-end gap-2"><Button type="button" variant="outline" onClick={() => setLitigeOpen(false)}>Annuler</Button><Button type="submit" disabled={savingLitige || litigeMotif.trim().length < 3}>{savingLitige ? "Enregistrement..." : "Enregistrer le litige"}</Button></div>
              </form>
            </DialogContent>
          </Dialog>
        </div>
      </MainLayout>
    </ProtectedRoute>
  );
};

export default ProprietairesTerres;
