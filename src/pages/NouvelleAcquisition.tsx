import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useNavigate, useSearchParams, useParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { ChevronLeft, ChevronRight, Loader2, BriefcaseBusiness, UserRound, UserCog, FileText, CheckCircle2, MapPin } from "lucide-react";
import { Etape0Offre } from "@/components/forms/acquisition/Etape0Offre";
import { EtapeClientDynamique } from "@/components/forms/acquisition/EtapeClientDynamique";
import { EtapeRepresentantDynamique } from "@/components/forms/acquisition/EtapeRepresentantDynamique";
import { EtapeDocumentsContratsDynamiques } from "@/components/forms/acquisition/EtapeDocumentsContratsDynamiques";
import { EtapeConfirmationDossier } from "@/components/forms/acquisition/EtapeConfirmationDossier";
import { EtapeParcelleDynamique } from "@/components/forms/acquisition/EtapeParcelleDynamique";
import { supabase } from "@/integrations/supabase/client";
import { uploadFile, resolveStorageUrl } from "@/utils/storage";
import { offlineUpdate, offlineUpsert } from "@/lib/offlineWrite";
import { useToast } from "@/hooks/use-toast";
import { SyncStatusBadge, type SyncState } from "@/components/offline/SyncStatusBadge";
import { getSafeErrorMessage } from "@/lib/safeError";
import { calculPrixEffectif } from "@/lib/pricing";
import { buildContractFormSnapshot, pickOfferForContract } from "@/lib/contractFormSnapshot";
import { usePromotionActive } from "@/hooks/usePromotionActive";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { PERMISSIONS } from "@/lib/roles";
import { parsePhoneNumberFromString } from "libphonenumber-js/max";
import { recalculateContract } from "@/lib/clientContract";
import { isRestorableNewClientDraft, shouldRestoreNewClientDraft } from "@/lib/clientDraft";


type Step = { code:string; titre:string; description?:string; ordre:number; obligatoire:boolean };

const IDENTITY_DOCUMENT_FIELDS: Record<string, { field: string; column: string; bucket: string }> = {
  client_photo_profil: { field: "photo_profil", column: "photo_profil_url", bucket: "photos-profils" },
  client_piece_recto: { field: "photo_piece_recto", column: "fichier_piece_recto_url", bucket: "pieces-identite" },
  client_piece_verso: { field: "photo_piece_verso", column: "fichier_piece_verso_url", bucket: "pieces-identite" },
};

function recoverFile(file: any, preview: string | undefined, baseName: string): File | null {
  if (typeof File !== "undefined" && file instanceof File) return file;
  if (typeof preview !== "string" || !preview.startsWith("data:")) return null;
  try {
    const comma = preview.indexOf(",");
    if (comma < 0) return null;
    const header = preview.slice(0, comma);
    const mime = header.match(/^data:([^;]+)/)?.[1] || "application/octet-stream";
    const encoded = preview.slice(comma + 1);
    const bytes = header.includes(";base64")
      ? Uint8Array.from(atob(encoded), (character) => character.charCodeAt(0))
      : new TextEncoder().encode(decodeURIComponent(encoded));
    const extension = mime.includes("pdf") ? "pdf" : mime.includes("png") ? "png" : mime.includes("webp") ? "webp" : mime.includes("jpeg") ? "jpg" : "bin";
    return new File([bytes], baseName + "." + extension, { type: mime });
  } catch {
    return null;
  }
}

function restoreDraftFiles(draft: any): any {
  const restored = { ...(draft || {}) };
  for (const key of Object.keys(restored)) {
    if (!key.endsWith("_file")) continue;
    const base = key.slice(0, -5);
    const recovered = recoverFile(restored[key], restored[base + "_preview"], base);
    if (recovered) restored[key] = recovered;
  }
  // Older drafts stored a second copy of identity uploads in the documents step.
  // Keep the canonical identity fields as the single source of truth.
  for (const [code, { field }] of Object.entries(IDENTITY_DOCUMENT_FIELDS)) {
    const duplicateBase = "doc_" + code;
    if (!restored[field + "_preview"] && restored[duplicateBase + "_preview"]) restored[field + "_preview"] = restored[duplicateBase + "_preview"];
    if (!restored[field + "_file"] || !(restored[field + "_file"] instanceof File)) {
      const file = recoverFile(restored[field + "_file"], restored[field + "_preview"], field);
      if (file) restored[field + "_file"] = file;
    }
    delete restored[duplicateBase + "_file"];
    delete restored[duplicateBase + "_preview"];
  }
  return restored;
}

function stableUuid(namespace: string, key: string): string {
  const input = namespace + ":" + key;
  const hashes: number[] = [];
  for (const seed of [2166136261, 2246822519, 3266489917, 668265263]) {
    let hash = seed >>> 0;
    for (let index = 0; index < input.length; index++) {
      hash ^= input.charCodeAt(index);
      hash = Math.imul(hash, 16777619) >>> 0;
    }
    hashes.push(hash);
  }
  const hex = hashes.map((value) => value.toString(16).padStart(8, "0")).join("").slice(0, 32).split("");
  hex[12] = "5";
  hex[16] = ((parseInt(hex[16], 16) & 3) | 8).toString(16);
  const value = hex.join("");
  return value.slice(0, 8) + "-" + value.slice(8, 12) + "-" + value.slice(12, 16) + "-" + value.slice(16, 20) + "-" + value.slice(20);
}

const REPRESENTATIVE_DOCUMENT_CODES = new Set(["representant_piece_recto","representant_piece_verso","representant_photo_profil"]);
function hasDocumentFile(formData: any, code: string): boolean {
  const identity = IDENTITY_DOCUMENT_FIELDS[code];
  const field = identity?.field || (REPRESENTATIVE_DOCUMENT_CODES.has(code) ? code : "doc_" + code);
  const file = formData[field + "_file"];
  const preview = formData[field + "_preview"];
  return Boolean((typeof File !== "undefined" && file instanceof File) || (file && typeof file === "object" && file.name) || (typeof preview === "string" && preview.trim()));
}
function documentConditionActive(doc: any, formData: any, offer: any = formData.offre): boolean {
  const condition = doc.condition || {};
  const representativeActive = Boolean(formData.has_representant || ["personne_morale","famille_informelle"].includes(formData.type_personne));
  if (condition.when === "representant_active" && !representativeActive) return false;
  if (condition.when === "organisation_active" && formData.type_personne !== "personne_morale") return false;
  if (condition.when === "organisation_nature" && (!["personne_morale", "famille_informelle"].includes(String(formData.type_personne || "")) || (condition.nature_organisation_code && condition.nature_organisation_code !== formData.nature_organisation_code))) return false;
  if (condition.relation === "mandataire" && formData.representant_type !== "mandataire") return false;
  if (condition.signature_mode && condition.signature_mode !== String(formData.contract_signature_mode || "online")) return false;
  if (condition.when === "offre_plus" && !/PLUS|DELEGUE|\+/i.test(String(formData.formule_code || "") + " " + String(formData.formule_nom || ""))) return false;
  if (condition.when === "necessaire" && !formData.document_securisation_necessaire) return false;
  if (condition.when === "client_land" && !offer?.necessite_foncier_client) return false;
  if (condition.when === "acquisition" && !offer?.contrat_acquisition_requis) return false;
  return true;
}
const STEP_ICONS: Record<string, any> = { offre: BriefcaseBusiness, client: UserRound, parcelle: MapPin, cotitulaire: UserCog, documents: FileText, confirmation: CheckCircle2 };
const StoredAttachmentLinks=({formData}:{formData:any})=>{
  const [items,setItems]=useState<Array<{label:string;url:string;image:boolean}>>([]);
  const signature=Object.entries(formData||{}).filter(([key,value])=>key.endsWith("_preview")&&typeof value==="string"&&Boolean(value)).map(([key,value])=>key+":"+String(value)).join("|");
  useEffect(()=>{
    let active=true;
    void (async()=>{
      const entries=Object.entries(formData||{}).filter(([key,value])=>key.endsWith("_preview")&&typeof value==="string"&&Boolean(value));
      const resolved=await Promise.all(entries.map(async([key,value])=>{
        const source=String(value);
        if(/^(https?:|data:|blob:)/i.test(source)) return {label:key.replace(/_preview$/,"").replace(/^(doc_|contrat_)/,"").replace(/_/g," "),url:source,image:/^data:image\//i.test(source)||/\.(png|jpe?g|webp|gif)(\?|$)/i.test(source)};
        const name=key.toLowerCase();
        const buckets=name.includes("photo")||name.includes("profil")?["photos-profils","documents","documents-fonciers","pieces-identite"]:name.includes("foncier")||name.includes("croquis")?["documents-fonciers","documents","pieces-identite"]:name.includes("contrat")||name.startsWith("doc_")?["documents","documents-fonciers","pieces-identite"]:["pieces-identite","documents","documents-fonciers"];
        for(const bucket of buckets){try{const url=await resolveStorageUrl(bucket,source);if(url)return {label:key.replace(/_preview$/,"").replace(/^(doc_|contrat_)/,"").replace(/_/g," "),url,image:/\.(png|jpe?g|webp|gif)(\?|$)/i.test(url)};}catch{ continue; }}
        return null;
      }));
      if(active)setItems(resolved.filter(Boolean) as any[]);
    })();
    return()=>{active=false;};
  },[signature]);
  if(!items.length)return null;
  return <Card className="border-primary/20"><CardHeader className="pb-2"><CardTitle className="text-sm">Aperçu des photos et documents enregistrés</CardTitle></CardHeader><CardContent className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">{items.map((item,index)=><div key={item.label+index} className="min-w-0 rounded-lg border p-3"><p className="mb-2 truncate text-xs font-medium capitalize">{item.label}</p>{item.image?<a href={item.url} target="_blank" rel="noreferrer"><img src={item.url} alt={item.label} className="h-36 w-full rounded object-contain bg-muted/30"/></a>:<a href={item.url} target="_blank" rel="noreferrer" className="inline-flex items-center gap-2 text-sm text-primary underline"><FileText className="h-4 w-4"/>Ouvrir le document</a>}</div>)}</CardContent></Card>;
};


const buildLandInformation = (formData: any, offer: any) => {
  const family = String(offer?.famille_offre || formData.offre?.famille_offre || formData.offre_snapshot?.offer?.famille_offre || "").toUpperCase();
  return {
    famille_offre: family || null,
    propriete_fonciere: family === "PALMINVEST" ? "partenaire_agricapital" : "client",
    site_agricapital: formData.site_agricapital || null,
    superficie_contractuelle_ha: Number(formData.superficie_prevue || 0) || null,
    superficie_nette_ha: family === "PALMTERROIR" ? (Number(formData.superficie_prevue || 0) || null) : null,
    statut_foncier: formData.parcelle_statut_foncier || null,
    district_id: formData.parcelle_district_id || null,
    region_id: formData.parcelle_region_id || null,
    departement_id: formData.parcelle_departement_id || null,
    sous_prefecture_id: formData.parcelle_sous_prefecture_id || null,
    village_id: formData.parcelle_village_id || null,
    reference_parcelle: formData.parcelle_reference || null,
    coordonnees_gps: formData.parcelle_coordonnees_gps || null,
  };
};

const requiredContractForOffer = (formData: any) => {
  const family = String(formData.offre?.famille_offre || formData.famille_offre || formData.offre_snapshot?.offer?.famille_offre || "").toUpperCase();
  if (family === "PALMTERROIR") return { type: "accompagnement_agricole", field: "contrat_accompagnement_agricole", label: "Contrat d’accompagnement agricole" };
  if (family === "PALMINVEST" || family === "TERRAPALM") return { type: "contrat_acquisition_client", field: "contrat_contrat_acquisition_client", label: "Contrat d’acquisition" };
  return { type: "signe_client", field: "contrat_signe_client", label: "Contrat signé" };
};

const isPalmeDuRoi = (offer: any) => {
  const family = String(offer?.famille_offre || "").toUpperCase();
  const identity = [offer?.code, offer?.nom, family].filter(Boolean).join(" ");
  return family === "PALMEDUROI" || /palme[\s_-]*du[\s_-]*roi/i.test(identity) || /palmeduroi/i.test(identity);
};

const normalizeWorkflowSteps = (items: any[], offer: any): Step[] => {
  const kingPalm = isPalmeDuRoi(offer);
  const filtered = (items || []).filter((item: any) => {
    const code = String(item.code || "").toLowerCase();
    if (["documents", "enquete"].includes(code)) return false;
    if (!kingPalm && code === "parcelle") return false;
    return true;
  }).map((item: any) => ({ ...item }));
  if (kingPalm && !filtered.some((item: any) => String(item.code).toLowerCase() === "parcelle")) {
    filtered.splice(Math.min(2, filtered.length), 0, {
      code: "parcelle", titre: "Identification de la parcelle", ordre: 3, obligatoire: false,
    });
  }
  return filtered.map((item: any, index: number) => ({ ...item, ordre: index + 1 }));
};

const fallbackWorkflowSteps = (offer: any): Step[] => normalizeWorkflowSteps([
  { code: "offre", titre: "Offre et superficie", ordre: 1, obligatoire: true },
  { code: "client", titre: String(offer?.famille_offre || "").toUpperCase() === "PALMTERROIR" ? "Informations du souscripteur" : "Informations de l’acquéreur", ordre: 2, obligatoire: true },
  { code: "cotitulaire", titre: "Cotitulaire / mandataire", ordre: 3, obligatoire: true },
  { code: "confirmation", titre: "Confirmation", ordre: 4, obligatoire: true },
], offer);

const NouvelleAcquisition = ({ publicMode = false }: { publicMode?: boolean } = {}) => {
  const [formData,setFormData]=useState<any>({});
  const [steps,setSteps]=useState<Step[]>([]);
  const [current,setCurrent]=useState(0);
  const [brouillonId,setBrouillonId]=useState<string|null>(null);
  const [saving,setSaving]=useState(false);
  const [draftLoading,setDraftLoading]=useState(true);
  const [loadingSteps,setLoadingSteps]=useState(false);
  const [syncState,setSyncState]=useState<SyncState>("draft");
  const { id: routeId } = useParams();
  const recordId = publicMode ? undefined : routeId;
  const publicCommercialPhone = publicMode && /^\d{8,15}$/.test(routeId || "") ? String(routeId) : "";
  const [publicDone, setPublicDone] = useState<null | { identifier?: string }>(null);
  const [existingClientId,setExistingClientId]=useState<string|null>(null);
  const [existingAcquisitionId,setExistingAcquisitionId]=useState<string|null>(null);
  const [existingRecord,setExistingRecord]=useState<any|null>(null);
  const [editExisting,setEditExisting]=useState(false);
  const queuedMutationCountRef = useRef(0);
  const {toast}=useToast();
  const navigate=useNavigate();
  const { user } = useAuth();
  const { can } = usePermissions();
  const canEditExisting = Boolean(existingRecord?.client) && can("clients.update");
  const [searchParams, setSearchParams] = useSearchParams();
  const skipNextDraftRestoreRef = useRef(false);
  const {data:promotionActive}=usePromotionActive(formData.offre_id, formData.formule_code, !recordId, Number(formData.superficie_prevue || 0));

  useEffect(() => {
    if (publicMode && !formData.__public_mode) setFormData((previous: any) => ({ ...previous, __public_mode: true }));
  }, [publicMode, formData.__public_mode]);

  const updateFormData = useCallback((data: any) => setFormData((prev: any) => ({ ...prev, ...data })), []);

  useEffect(() => {
    const onQueued = () => {
      queuedMutationCountRef.current += 1;
      setSyncState("queued");
    };
    window.addEventListener("offline-mutation-queued", onQueued);
    return () => window.removeEventListener("offline-mutation-queued", onQueued);
  }, []);

  useEffect(()=>{
    const leadId=searchParams.get("lead_id");
    const prospectId=searchParams.get("prospect_id");
    if(!(leadId || prospectId)) return;
    const params: Record<string, string> = {
      lead_id: leadId || "",
      prospect_id: prospectId || "",
      commercial_id: searchParams.get("commercial_id") || "",
      nom: searchParams.get("nom") || "",
      prenoms: searchParams.get("prenoms") || "",
      telephone: searchParams.get("telephone") || "",
      whatsapp: searchParams.get("whatsapp") || "",
      email: searchParams.get("email") || "",
      district_id: searchParams.get("district_id") || "",
      region_id: searchParams.get("region_id") || "",
      departement_id: searchParams.get("departement_id") || "",
      sous_prefecture_id: searchParams.get("sous_prefecture_id") || "",
      village_id: searchParams.get("village_id") || "",
      domicile: searchParams.get("village") || "",
    };
    // Une URL ne doit préremplir que les valeurs réellement fournies.
    updateFormData(Object.fromEntries(Object.entries(params).filter(([, value]) => value !== "")));
  },[searchParams]);

  useEffect(()=>{
    const prospectId=searchParams.get("prospect_id");
    const leadId=searchParams.get("lead_id");
    const sourceId=prospectId||leadId;
    if(!sourceId) return;
    const isProspect=!!prospectId;
    let active=true;
    void (async()=>{
      const {data:source,error}=await (supabase as any).from(isProspect?"prospects":"leads").select("*").eq("id",sourceId).maybeSingle();
      if(error || !source || !active) return;
      let offerId="";
      if(source.offre_code){
        const {data:offer}=await (supabase as any).from("offres").select("id").eq("code",source.offre_code).maybeSingle();
        offerId=offer?.id||"";
      }
      if(!active) return;
      const mainPhone = parsePhoneNumberFromString(String(source.telephone || ""));
      const secondaryPhone = parsePhoneNumberFromString(String(source.telephone_secondaire || ""));
      const sourceValues = {
        ...(isProspect ? {prospect_id:source.id,lead_id:source.lead_id||undefined} : {lead_id:source.id,prospect_id:source.prospect_id||undefined}),
        type_personne:source.type_personne||"personne_physique",
        denomination_sociale:source.denomination_sociale||"",nature_organisation_code:source.nature_organisation_code||"",forme_juridique_code:source.forme_juridique_code||"",
        numero_enregistrement:source.numero_enregistrement||"",responsable_legal_nom:source.responsable_legal_nom||"",responsable_legal_prenoms:source.responsable_legal_prenoms||"",nombre_membres:source.nombre_membres||null,
        nom:source.nom||"", prenoms:source.prenoms||"",
        telephone:source.telephone||"",
        telephone_indicatif:source.telephone_indicatif || (mainPhone?.countryCallingCode ? "+" + mainPhone.countryCallingCode : ""),
        telephone_local:source.telephone_local || mainPhone?.nationalNumber || "",
        telephone_secondaire:source.telephone_secondaire||"",
        telephone_secondaire_indicatif:source.telephone_secondaire_indicatif || (secondaryPhone?.countryCallingCode ? "+" + secondaryPhone.countryCallingCode : ""),
        telephone_secondaire_local:source.telephone_secondaire_local || secondaryPhone?.nationalNumber || "",
        whatsapp:source.whatsapp||"", whatsapp_indicatif:source.whatsapp_indicatif||"", whatsapp_local:source.whatsapp_local||source.whatsapp||"", email:source.email||"",
        district_id:source.district_id||"", region_id:source.region_id||"",
        departement_id:source.departement_id||"", sous_prefecture_id:source.sous_prefecture_id||"",
        village_id:source.village_id||"", domicile:source.lieu_residence||source.domicile_residence||source.domicile||source.campement_quartier||source.region_residence||source.localite||"",
        domicile_residence:source.lieu_residence||source.domicile_residence||source.domicile||source.campement_quartier||source.region_residence||source.localite||"",
        offre_id:offerId,
        commercial_id:source.assigned_to||undefined,
      };
      // Keep the source formula when it still exists in the current offer configuration.
      // The first acquisition step validates it against the latest active formulas.
      updateFormData({
        ...Object.fromEntries(Object.entries(sourceValues).filter(([, value]) => value !== "" && value !== null && value !== undefined)),
        formule_code: source.formule_code || "",
        formule_nom: source.formule_nom || "",
        formule_confirmed: false,
      });
    })();
    return ()=>{active=false;};
  },[searchParams]);

  useEffect(()=>{
    if(!recordId) return;
    let active=true;
    setDraftLoading(true);
    void (async()=>{
      try{
        let acquisition:any=null;
        const acquisitionResult=await (supabase as any).from("acquisitions").select("*").eq("id",recordId).maybeSingle();
        if(acquisitionResult.error) throw acquisitionResult.error;
        acquisition=acquisitionResult.data;
        let client:any = null;
        if (acquisition?.client_id) {
          const clientResult=await (supabase as any).from("clients").select("*").eq("id",acquisition.client_id).maybeSingle();
          if(clientResult.error) throw clientResult.error;
          client=clientResult.data;
        } else {
          const byId=await (supabase as any).from("clients").select("*").eq("id",recordId).maybeSingle();
          if(byId.error) throw byId.error;
          client=byId.data;
          if(!client) {
            const byBusinessId=await (supabase as any).from("clients").select("*").eq("id_unique",recordId).maybeSingle();
            if(byBusinessId.error) throw byBusinessId.error;
            client=byBusinessId.data;
          }
        }
        const clientId=client?.id||acquisition?.client_id||recordId;
        if(!client) throw new Error("Dossier client introuvable.");
        if (String(client.id_unique || "").startsWith("AC_B")) {
          navigate(`/beneficiaire-particulier/${encodeURIComponent(client.id)}`, { replace: true });
          return;
        }
        if(!acquisition){
          const result=await (supabase as any).from("acquisitions").select("*").eq("client_id",client.id).order("created_at",{ascending:false}).limit(1).maybeSingle();
          if(result.error) throw result.error;
          acquisition=result.data;
        }
        const acquisitionSnapshot = acquisition?.offre_snapshot && Object.keys(acquisition.offre_snapshot).length
          ? acquisition.offre_snapshot : null;
        const clientSnapshot = client?.offre_snapshot && Object.keys(client.offre_snapshot).length
          ? client.offre_snapshot : null;
        const savedSnapshot = acquisitionSnapshot || clientSnapshot || {};
        const offerId = acquisition?.offre_id || client.offre_id || savedSnapshot.offer?.id || "";
        // Existing dossiers must load the saved offer snapshot, never today's live catalogue.
        const offer:any = savedSnapshot.offer ? {
          ...savedSnapshot.offer, id: savedSnapshot.offer.id || offerId,
          formules_configuration: Array.isArray(savedSnapshot.offer.formules_configuration) ? savedSnapshot.offer.formules_configuration : [],
        } : {
          id: offerId, code: client.famille_offre || client.parcours_code || "",
          nom: client.formule_nom || client.famille_offre || "Offre enregistrée",
          famille_offre: client.famille_offre, parcours_code: client.parcours_code, formules_configuration: [],
        };
        const savedFormula = savedSnapshot.formula || {};
        const [docsResult,repResult]=await Promise.all([
          (supabase as any).from("documents_acquisition").select("*").eq("client_id",client.id).order("created_at",{ascending:false}),
          (supabase as any).from("client_cotitulaires_mandataires").select("*").eq("client_id",client.id).order("created_at",{ascending:false}).limit(1).maybeSingle()
        ]);
        if(docsResult.error) throw docsResult.error;
        if(repResult.error) throw repResult.error;
        const values:any={...client,commercial_id:client.commercial_id||acquisition?.created_by||"",offre_id:offerId,offre:offer,
          offre_snapshot:savedSnapshot,
          formule_code:acquisition?.formule_code||savedFormula.code||client.formule_code||"",
          formule_nom:acquisition?.formule_nom||savedFormula.nom||client.formule_nom||"",
          formule_confirmed:true,superficie_prevue:String(acquisition?.superficie_ha??savedSnapshot.contract?.superficie_ha??client.total_hectares??client.superficie_ha??""),
          photo_profil_preview:client.photo_profil_url||"",photo_piece_recto_preview:client.fichier_piece_recto_url||"",
          photo_piece_verso_preview:client.fichier_piece_verso_url||"",contrat_lu:true,documents_authentiques:true,autorisation_donnees:true};
        const landInfo=client.metadata?.informations_foncieres||{};
        Object.assign(values,{
          site_agricapital:landInfo.site_agricapital||"",
          parcelle_statut_foncier:landInfo.statut_foncier||"",
          parcelle_district_id:landInfo.district_id||"",
          parcelle_region_id:landInfo.region_id||"",
          parcelle_departement_id:landInfo.departement_id||"",
          parcelle_sous_prefecture_id:landInfo.sous_prefecture_id||"",
          parcelle_village_id:landInfo.village_id||"",
          parcelle_reference:landInfo.reference_parcelle||"",
          parcelle_coordonnees_gps:landInfo.coordonnees_gps||"",
        });
        if(repResult.data) Object.assign(values,{
          has_representant:true,representant_type:repResult.data.type_relation||"cotitulaire",
          representant_lien:repResult.data.lien_client||"",representant_civilite:repResult.data.civilite||"",
          representant_nom:repResult.data.nom||"",representant_prenoms:repResult.data.prenoms||"",
          representant_date_naissance:repResult.data.date_naissance||"",representant_lieu_naissance:repResult.data.lieu_naissance||"",
          representant_nationalite:repResult.data.nationalite||"",representant_type_piece:repResult.data.type_piece||"",
          representant_numero_piece:repResult.data.numero_piece||"",representant_date_delivrance:repResult.data.date_delivrance_piece||"",
          representant_telephone:repResult.data.telephone||"",representant_telephone_indicatif:repResult.data.telephone_indicatif||"",
          representant_telephone_local:repResult.data.telephone_local||"",representant_whatsapp:repResult.data.whatsapp||"",
          representant_whatsapp_indicatif:repResult.data.whatsapp_indicatif||"",representant_whatsapp_local:repResult.data.whatsapp_local||"",
          representant_email:repResult.data.email||"",representant_adresse:repResult.data.adresse||"",
          representant_photo_profil_preview:repResult.data.photo_profil_url||"",
          representant_piece_recto_preview:repResult.data.piece_recto_url||"",
          representant_piece_verso_preview:repResult.data.piece_verso_url||"",
          representant_photo_profil_path:repResult.data.photo_profil_url||"",
          representant_piece_recto_path:repResult.data.piece_recto_url||"",
          representant_piece_verso_path:repResult.data.piece_verso_url||"",
        });
        if(!repResult.data && ["personne_morale","famille_informelle"].includes(client.type_personne)) Object.assign(values,{
          has_representant:true,representant_type:client.type_personne==="personne_morale"?"representant_legal":"representant_principal",
          representant_nom:client.responsable_legal_nom||"",representant_prenoms:client.responsable_legal_prenoms||"",
          representant_telephone:client.responsable_legal_telephone||"",
        });
        for(const doc of docsResult.data||[]){
          const code=String(doc.code_document||doc.type_document||"");
          if(code==="client_photo_profil") values.photo_profil_preview=doc.fichier_url||values.photo_profil_preview;
          else if(code==="client_piece_recto") values.photo_piece_recto_preview=doc.fichier_url||values.photo_piece_recto_preview;
          else if(code==="client_piece_verso") values.photo_piece_verso_preview=doc.fichier_url||values.photo_piece_verso_preview;
          else if(doc.categorie==="contrat"||code.includes("contrat")){
            const family=String(offer?.famille_offre||savedSnapshot.offer?.famille_offre||"").toUpperCase();
            if(code==="contrat_signe_client"&&family==="PALMTERROIR") values.contrat_accompagnement_agricole_preview=doc.fichier_url||"";
            else if(code==="contrat_signe_client"&&(family==="PALMINVEST"||family==="TERRAPALM")) values.contrat_contrat_acquisition_client_preview=doc.fichier_url||"";
            else if(code==="contrat_signe_client") values.contrat_signe_client_preview=doc.fichier_url||"";
            else values["contrat_"+code+"_preview"]=doc.fichier_url||"";
            values["contrat_"+(code==="contrat_signe_client"?(family==="PALMTERROIR"?"accompagnement_agricole":family==="PALMINVEST"||family==="TERRAPALM"?"contrat_acquisition_client":"signe_client"):code)+"_statut"]=doc.statut||"a_preparer";
          }
          else values["doc_"+code+"_preview"]=doc.fichier_url||"";
        }
        if(!active)return;
        setExistingClientId(client.id);setExistingAcquisitionId(acquisition?.id||null);
        setExistingRecord({client,acquisition,offer,snapshot:savedSnapshot,representative:repResult.data||null});setEditExisting(false);setCurrent(0);setFormData(values);
      }catch(error:any){if(active)toast({variant:"destructive",title:"Dossier impossible à ouvrir",description:getSafeErrorMessage(error)});}
      finally{if(active)setDraftLoading(false);}
    })();
    return()=>{active=false;};
  },[recordId,navigate]);

  // Un clic explicite sur « Nouveau client » démarre toujours une fiche vierge.
  // Après le premier chargement, l'URL est nettoyée : un rechargement ultérieur
  // pourra alors restaurer le brouillon de création interrompue.
  useEffect(() => {
    let mounted = true;

    if (publicMode) {
      setFormData((previous: any) => Object.keys(previous).length ? previous : { __public_mode: true, contract_signature_mode: "online", commercial_contact: publicCommercialPhone });
      setDraftLoading(false);
      return () => { mounted = false; };
    }

    if (skipNextDraftRestoreRef.current) {
      skipNextDraftRestoreRef.current = false;
      return () => { mounted = false; };
    }

    if (recordId) {
      setBrouillonId(null);
      setDraftLoading(true);
      return () => { mounted = false; };
    }

    const isLeadOrProspectConversion = Boolean(searchParams.get("lead_id") || searchParams.get("prospect_id"));
    const explicitNewRequest = searchParams.get("nouveau") === "1";

    setFormData({});
    setBrouillonId(null);
    setCurrent(0);
    setSyncState("draft");

    if (isLeadOrProspectConversion) {
      setDraftLoading(false);
      return () => { mounted = false; };
    }

    if (explicitNewRequest) {
      if (!user?.id) {
        setDraftLoading(true);
        return () => { mounted = false; };
      }
      const previousDraftKey = `agricapital:client-draft:${user.id}`;
      try { window.localStorage.removeItem(previousDraftKey); } catch { /* stockage local indisponible */ }
      setDraftLoading(false);
      const nextParams = new URLSearchParams(searchParams);
      nextParams.delete("nouveau");
      skipNextDraftRestoreRef.current = true;
      setSearchParams(nextParams, { replace: true });
      return () => { mounted = false; };
    }

    if (!shouldRestoreNewClientDraft({ recordId, isLeadOrProspectConversion, explicitNewRequest })) {
      setDraftLoading(false);
      return () => { mounted = false; };
    }

    setDraftLoading(true);
    (async () => {
      let key = "";
      try {
        const currentUser = user;
        if (!currentUser) return;
        key = `agricapital:client-draft:${currentUser.id}`;
        const raw = window.localStorage.getItem(key);
        if (!raw || !mounted) return;

        const draft = JSON.parse(raw);
        if (!isRestorableNewClientDraft(draft, currentUser.id)) {
          window.localStorage.removeItem(key);
          return;
        }

        setBrouillonId(key);
        const restoredDraft = restoreDraftFiles(draft.donnees || {});
        setFormData(restoredDraft);
        setCurrent(Math.max(0, Number(draft.etape_actuelle || 0)));
      } catch (error) {
        if (key) window.localStorage.removeItem(key);
        setFormData({});
        setBrouillonId(null);
        setCurrent(0);
        console.warn("[Client] Brouillon local invalide; le formulaire démarre vierge.", error);
      } finally {
        if (mounted) setDraftLoading(false);
      }
    })();

    return () => { mounted = false; };
  }, [user?.id, searchParams, recordId, setSearchParams]);

  useEffect(()=>{
    if(recordId){
      const savedSteps = Array.isArray(formData.offre_snapshot?.workflow?.steps) ? formData.offre_snapshot.workflow.steps : [];
      const savedOffer = formData.offre_snapshot?.offer || formData.offre || { famille_offre: formData.famille_offre };
      const family = String(savedOffer?.famille_offre || formData.famille_offre || "").toUpperCase();
      const normalizedSavedSteps = normalizeWorkflowSteps(savedSteps, savedOffer);
      const configuredSteps = (normalizedSavedSteps.length ? normalizedSavedSteps : fallbackWorkflowSteps(savedOffer)).map((item:any)=>({
        ...item,
        titre:item.code==="client" ? (family==="PALMTERROIR" ? "Informations du souscripteur" : "Informations de l’acquéreur") : item.titre,
      }));
      setSteps(configuredSteps);
      setCurrent(v=>Math.min(v,Math.max(0,configuredSteps.length-1)));
      setLoadingSteps(false);
      return;
    }
    if(!formData.offre_id){ setSteps([]); setCurrent(0); return; }
    let mounted=true;
    (async()=>{
      setLoadingSteps(true);
      const {data,error}=await (supabase as any).from("offre_formulaire_etapes")
        .select("code,titre,description,ordre,obligatoire").eq("offre_id",formData.offre_id).eq("actif",true).order("ordre");
      if(!mounted)return;
      if(error)toast({variant:"destructive",title:"Parcours indisponible",description:getSafeErrorMessage(error)});
      const currentOffer = formData.offre || formData.offre_snapshot?.offer || { famille_offre: formData.famille_offre };
      const normalizedSteps = normalizeWorkflowSteps(data||[], currentOffer);
      const configuredSteps = normalizedSteps.length ? normalizedSteps : fallbackWorkflowSteps(currentOffer);
      setSteps(configuredSteps);
      setCurrent(v=>Math.min(v,Math.max(0,configuredSteps.length-1)));
      setLoadingSteps(false);
    })();
    return()=>{mounted=false;};
  },[formData.offre_id,recordId,formData.offre_snapshot?.workflow]);

  const activeSteps=useMemo(()=>steps.length?steps:fallbackWorkflowSteps(formData.offre||formData.offre_snapshot?.offer||{}),[steps,formData.offre,formData.offre_snapshot?.offer]);
  const step=activeSteps[current];

  const validateStep=async()=>{
    if(!step)return false;
    const validationOfferFamily = String(formData.offre?.famille_offre || formData.famille_offre || "").toUpperCase();
    const validationOfferCode = String(formData.offre?.code || "").toUpperCase();
    const supportedContractOffer = /PALMINVEST|TERRAPALM|PALMTERROIR/.test(validationOfferFamily + " " + validationOfferCode);
    const contractSignatureMode = String(formData.contract_signature_mode || "online");
    if(step.code==="offre" && !recordId){
      if((publicMode?String(formData.commercial_contact||"").replace(/\D/g,"").length<8:!formData.commercial_id)||!formData.offre_id||Number(formData.superficie_prevue)<=0){
        toast({variant:"destructive",title:"Étape incomplète",description:publicMode?"Renseignez le contact du commercial, une offre et la superficie.":"Sélectionnez le commercial responsable, une offre et renseignez la superficie."}); return false;
      }
      const configuredFormulas = Array.isArray(formData.offre?.formules_configuration) ? formData.offre.formules_configuration : [];
      if(configuredFormulas.length === 0){
        toast({variant:"destructive",title:"Offre mal configurée",description:"Cette offre n’a aucune formule enregistrée dans Paramètres > Offres. Aucun tarif générique ne sera utilisé."}); return false;
      }
      const selectedFormula = configuredFormulas.find((formula: any) => formula.code === formData.formule_code);
      if(!selectedFormula){
        toast({variant:"destructive",title:"Formule obligatoire",description:"Choisissez explicitement une formule configurée avant de passer à l’étape suivante."}); return false;
      }
      const sharedTariff = selectedFormula.utilise_tarif_commun === true;
      const effectiveValue = (key: string) => selectedFormula[key] ?? (sharedTariff ? formData.offre?.[key] : null);
      const requiredValues = [
        ["paiement initial", effectiveValue("montant_pi_par_ha")],
        ["coût total", effectiveValue("montant_total_par_ha") ?? effectiveValue("montant_cash_par_ha")],
        ["mensualité", effectiveValue("mensualite_par_ha")],
        ["durée", effectiveValue("duree_paiement_mois")],
      ] as const;
      const missingValues = requiredValues.filter(([, value]) => value === null || value === undefined || Number(value) <= 0);
      if (missingValues.length) {
        toast({variant:"destructive",title:"Formule incomplète",description:"Corrigez Paramètres > Offres : " + missingValues.map(([label]) => label).join(", ") + ". L’étape suivante reste bloquée tant que les paramètres sont incomplets."});
        return false;
      }
    }
    if(step.code==="offre"&&!recordId&&!formData.formule_code){
      toast({variant:"destructive",title:"Formule obligatoire",description:"Choisissez d’abord la formule exacte de l’offre avant de passer à l’étape Client."}); return false;
    }
    if(step.code==="client"){
      const typePersonne=formData.type_personne||"personne_physique";
      const commonMissing=["telephone","domicile"].filter(f=>!formData[f]);
      const physicalMissing=typePersonne==="personne_physique" ? ["civilite","nom","prenoms","date_naissance","lieu_naissance","nationalite","statut_marital","type_piece","numero_piece"].filter(f=>!formData[f]) : [];
      const organisationMissing=typePersonne==="personne_morale" ? ["denomination_sociale","nature_organisation_code","responsable_legal_nom","responsable_legal_prenoms"].filter(f=>!formData[f]) : [];
      const familyMissing=typePersonne==="famille_informelle" ? ["denomination_sociale","nature_organisation_code","responsable_legal_nom","responsable_legal_prenoms"].filter(f=>!formData[f]) : [];
      const identityMissing=typePersonne==="personne_physique" && ((!formData.photo_piece_recto_file&&!formData.photo_piece_recto_preview)||(!formData.photo_piece_verso_file&&!formData.photo_piece_verso_preview)||(!formData.photo_profil_file&&!formData.photo_profil_preview));

      if(commonMissing.length||physicalMissing.length||organisationMissing.length||familyMissing.length||identityMissing||(typePersonne==="famille_informelle"&&Number(formData.nombre_membres||0)<2)){
        const missing=[...commonMissing,...physicalMissing,...organisationMissing,...familyMissing];
        const reason=missing.length ? "Champs à compléter : "+missing.join(", ") : identityMissing ? "La photo du client et les deux faces de sa pièce d’identité sont obligatoires." : "Un groupe familial doit compter au moins deux membres.";
        toast({variant:"destructive",title:"Fiche client incomplète",description:reason}); return false;
      }
    }
    if(step.code==="cotitulaire"){
      const needsRepresentative=Boolean(formData.has_representant)||["personne_morale","famille_informelle"].includes(formData.type_personne)||Boolean(formData.offre?.necessite_cotitulaire);
      if(needsRepresentative){
        const repFields=["representant_type","representant_nom","representant_prenoms","representant_type_piece","representant_numero_piece","representant_telephone"];
        const missingFiles=["representant_piece_recto","representant_piece_verso","representant_photo_profil"].filter(field=>!formData[field+"_file"]&&!formData[field+"_preview"]&&!formData[field+"_path"]);
        if(repFields.some(f=>!formData[f])||missingFiles.length){
          toast({variant:"destructive",title:"Identité du représentant incomplète",description:"Renseignez sa qualité, son nom, ses prénoms, son téléphone, le type et le numéro de sa pièce, son recto, son verso et sa photo."});return false;
        }
        if(formData.representant_type==="mandataire"&&contractSignatureMode==="paper_scan"&&!hasDocumentFile(formData,"procuration_representant")){
          toast({variant:"destructive",title:"Procuration manquante",description:"Joignez la procuration signée du mandataire."});return false;
        }
      }
    }
    if(step.code==="documents"){
      const docs = recordId
        ? (Array.isArray(formData.offre_snapshot?.workflow?.documents) ? formData.offre_snapshot.workflow.documents : [])
        : ((await (supabase as any).from("offre_formulaire_documents").select("*").eq("offre_id",formData.offre_id).eq("actif",true).order("ordre")).data || []);
      for(const doc of docs){
        if (IDENTITY_DOCUMENT_FIELDS[doc.code] && (formData.type_personne || "personne_physique") !== "personne_physique") continue;
        if (REPRESENTATIVE_DOCUMENT_CODES.has(doc.code) || doc.code === "procuration_representant") continue;
        if(!documentConditionActive(doc,formData)){continue;}
        if(doc.obligatoire&&!hasDocumentFile(formData, doc.code)){toast({variant:"destructive",title:"Pièce obligatoire manquante",description:doc.libelle});return false;}
      }
    }
    if(step.code==="confirmation"){
      if(!formData.contrat_lu){toast({variant:"destructive",title:"Validation finale requise",description:"Le Client doit avoir pris connaissance des documents contractuels."});return false;}
      if(contractSignatureMode==="online"&&!formData.client_signature_data_url){toast({variant:"destructive",title:"Signature électronique manquante",description:"Le signataire doit apposer sa signature à l’étape 2 avant de générer le contrat."});return false;}
      const requiredContract=requiredContractForOffer(formData);
      const contractPresent=Boolean(formData[requiredContract.field+"_file"]||formData[requiredContract.field+"_preview"]||(requiredContract.field!=="contrat_signe_client"&&(formData.contrat_signe_client_file||formData.contrat_signe_client_preview)));
      if(supportedContractOffer||contractSignatureMode==="online"){
        const {data:currentOffer}=await (supabase as any).from("offres").select("*").eq("id",formData.offre_id).maybeSingle();
        const currentContractSnapshot=buildContractFormSnapshot(formData,pickOfferForContract(formData,currentOffer),promotionActive);
        if(!currentContractSnapshot||!formData.__generated_contract_id||formData.__generated_contract_fingerprint!==currentContractSnapshot.fingerprint){
          toast({variant:"destructive",title:"Contrat officiel à générer",description:"Générez et prévisualisez le contrat complet à partir des informations définitives avant de valider le dossier."});return false;
        }
        if(contractSignatureMode==="paper_scan"&&formData.__signed_contract_fingerprint!==currentContractSnapshot.fingerprint){
          toast({variant:"destructive",title:"Signature papier manquante ou obsolète",description:"Téléchargez la version actuelle, faites-la signer, puis téléversez le PDF signé à cette étape."});return false;
        }
      }else if(contractSignatureMode==="paper_scan"&&!contractPresent){
        toast({variant:"destructive",title:"Contrat obligatoire manquant",description:"Veuillez joindre le "+requiredContract.label.toLowerCase()+" signé."});return false;
      }
    }
    return true;
  };

  const draftSaveInFlight = useRef(false);
  const draftSaveAgain = useRef(false);
  const submitInFlightRef = useRef(false);
  const pendingSubmitRetryRef = useRef(false);
  const saveDraft=async(index:number, draftData: any = formData):Promise<string|null>=>{
    const currentUser = user;
    if(!currentUser)return null;
    const payload={...draftData,parcours_code:draftData.offre_code||null};
    // Les brouillons sont exclusivement locaux. On conserve les aperçus des fichiers
    // pour pouvoir les reconstruire au rechargement, sans écrire en base.
    for (const [code, { field }] of Object.entries(IDENTITY_DOCUMENT_FIELDS)) {
      delete payload["doc_" + code + "_file"];
      delete payload[field + "_file"];
      if (!payload[field + "_preview"] && formData["doc_" + code + "_preview"]) payload[field + "_preview"] = formData["doc_" + code + "_preview"];
    }
    const key = `agricapital:client-draft:${currentUser.id}`;
    window.localStorage.setItem(key, JSON.stringify({id:key,created_by:currentUser.id,draft_type:"new_acquisition",etape_actuelle:index,donnees:payload,updated_at:new Date().toISOString()}));
    setBrouillonId(key);
    setSyncState("draft");
    return key;
  };

  // Sauvegarde automatique après une courte pause de saisie. Le brouillon reste
  // conservé même si l’étape finale échoue; aucune actualisation n’est requise.
  useEffect(() => {
    if (recordId || draftLoading || saving || !user || !Object.keys(formData).length) return;
    const hasMeaningfulData = Boolean(formData.offre_id || formData.lead_id || formData.prospect_id || formData.nom || formData.telephone);
    if (!hasMeaningfulData) return;
    const timer = window.setTimeout(async () => {
      if (draftSaveInFlight.current) { draftSaveAgain.current = true; return; }
      draftSaveInFlight.current = true;
      try {
        await saveDraft(current);
      } catch (error) {
        console.warn("[Acquisition] Sauvegarde automatique en attente", error);
        setSyncState("queued");
      } finally {
        draftSaveInFlight.current = false;
        if (draftSaveAgain.current) {
          draftSaveAgain.current = false;
          window.setTimeout(() => {
            if (!draftSaveInFlight.current) {
              draftSaveInFlight.current = true;
              void saveDraft(current).catch((error) => {
                console.warn("[Acquisition] Reprise de sauvegarde en attente", error);
                setSyncState("queued");
              }).finally(() => { draftSaveInFlight.current = false; });
            }
          }, 250);
        }
      }
    }, 1200);
    return () => window.clearTimeout(timer);
  }, [formData, current, brouillonId, draftLoading, saving, user]);

  useEffect(() => {
    const persistDraft = () => {
      if (recordId || !user || draftLoading || saving || !Object.keys(formData).length) return;
      void saveDraft(current).catch((error) => console.warn("[Client] Conservation du brouillon impossible", error));
    };
    const onVisibilityChange = () => { if (document.visibilityState === "hidden") persistDraft(); };
    document.addEventListener("visibilitychange", onVisibilityChange);
    window.addEventListener("pagehide", persistDraft);
    return () => {
      document.removeEventListener("visibilitychange", onVisibilityChange);
      window.removeEventListener("pagehide", persistDraft);
    };
  }, [current, formData, draftLoading, saving, user]);

  const next=async()=>{if(recordId){setCurrent(v=>Math.min(activeSteps.length-1,v+1));return;}if(!(await validateStep()))return;setSaving(true);try{const i=Math.min(activeSteps.length-1,current+1);try{await saveDraft(i);}catch{setSyncState("queued");}setCurrent(i);}finally{setSaving(false);}};

  const submit=async(retryAttempt = 0)=>{
    if (submitInFlightRef.current) return;
    if(!(await validateStep()))return;
    if(publicMode){
      if(!formData.contrat_lu||!formData.autorisation_donnees){toast({variant:"destructive",title:"Validation finale requise",description:"Cochez les deux validations pour soumettre votre dossier."});return;}
      submitInFlightRef.current = true;
      setSaving(true);
      try{
        const sessionKey=String(formData.__public_session||crypto.randomUUID());
        if(!formData.__public_session)setFormData((previous:any)=>({...previous,__public_session:sessionKey}));
        const toBase64=(file:File)=>new Promise<string>((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(String(reader.result).split(",")[1]||"");reader.onerror=()=>reject(reader.error);reader.readAsDataURL(file);});
        const files:Record<string,{bucket:string;path:string}>={...(formData.__public_uploaded||{})};
        const fields=["photo_profil","photo_piece_recto","photo_piece_verso",...(formData.representant_nom?["representant_photo_profil","representant_piece_recto","representant_piece_verso"]:[])];
        for(const field of fields){
          if(files[field])continue;
          const file=recoverFile(formData[field+"_file"],formData[field+"_preview"],field);
          if(!file)continue;
          const {data,error}=await supabase.functions.invoke("public-acquisition",{body:{action:"upload",session_key:sessionKey,field,filename:file.name,content_type:file.type||"image/jpeg",data_base64:await toBase64(file)}});
          if(error)throw error;
          if((data as any)?.error)throw new Error((data as any).error);
          files[field]={bucket:(data as any).bucket,path:(data as any).path};
        }
        setFormData((previous:any)=>({...previous,__public_uploaded:files}));
        const representant:any={};
        if(formData.representant_nom){
          for(const k of ["type","nom","prenoms","civilite","date_naissance","lieu_naissance","nationalite","type_piece","numero_piece","date_delivrance_piece","telephone","telephone_indicatif","telephone_local","email","adresse","lien_client"]){
            const v=formData["representant_"+k]; if(v!==undefined&&v!==null&&v!=="")representant[k==="type"?"type_relation":k]=v;
          }
        }
        const form:any={};
        for(const [k,v] of Object.entries(formData)){
          if(k.startsWith("__")||k.endsWith("_file")||k.endsWith("_preview")||k.startsWith("representant_")||k.startsWith("doc_")||k==="offre"||k==="offre_snapshot"||k==="client_signature_data_url")continue;
          if(v===undefined||v===null||typeof v==="object"||typeof v==="function")continue;
          form[k]=v;
        }
        const {data,error}=await supabase.functions.invoke("public-acquisition",{body:{action:"submit",session_key:sessionKey,form,representant,files,contract_id:formData.__generated_contract_id||null}});
        if(error)throw error;
        if((data as any)?.error)throw new Error((data as any).error);
        setPublicDone({identifier:(data as any)?.client_identifier});
      }catch(error:any){
        toast({variant:"destructive",title:"Envoi impossible",description:getSafeErrorMessage(error)});
      }finally{
        submitInFlightRef.current = false;
        setSaving(false);
      }
      return;
    }
    if(!formData.contrat_lu||!formData.documents_authentiques||!formData.autorisation_donnees){
      toast({variant:"destructive",title:"Validation incomplète",description:"Les validations finales sont obligatoires."});return;
    }
    const queuedBeforeSubmit = queuedMutationCountRef.current;
    submitInFlightRef.current = true;
    setSaving(true);
    try{
      const currentUser = user;
      if(!currentUser)throw new Error("Session utilisateur introuvable");
      // Une conversion déjà finalisée doit rouvrir le client existant, jamais créer
      // un second client à partir du même lead ou prospect.
      const sourceKind = formData.prospect_id ? "prospects" : formData.lead_id ? "leads" : null;
      const sourceId = formData.prospect_id || formData.lead_id;
      if (!recordId && sourceKind && sourceId && navigator.onLine) {
        const { data: sourceRecord, error: sourceError } = await (supabase as any)
          .from(sourceKind).select("id,client_id,statut").eq("id", sourceId).maybeSingle();
        if (sourceError) throw sourceError;
        if (sourceRecord?.client_id) {
          toast({ title: "Conversion déjà effectuée", description: "Ce dossier est déjà rattaché à un client. La fiche existante va être ouverte pour éviter tout doublon." });
          navigate("/acquisitions/" + sourceRecord.client_id);
          return;
        }
        if (String(sourceRecord?.statut || "").toLowerCase() === "converti") {
          throw new Error("Ce dossier est marqué comme converti mais aucun client lié n’a été retrouvé. Vérification manuelle nécessaire pour éviter de créer un doublon.");
        }
      }
      // L'identifiant du client est créé une seule fois par brouillon, puis réutilisé
      // lors des reprises réseau. Le téléphone et le nom ne sont pas des clés primaires.
      const draftClientId = String(recordId || formData.__client_draft_id || (
        typeof crypto !== "undefined" && typeof crypto.randomUUID === "function"
          ? crypto.randomUUID()
          : stableUuid(currentUser.id, "client-draft:" + Date.now() + ":" + Math.random())
      ));
      setFormData((previous: any) => ({ ...previous, __client_draft_id: draftClientId }));
      const savedDraftId = await saveDraft(current, { ...formData, __client_draft_id: draftClientId });
      const stableClientId = draftClientId;
      const {data:baseOffer,error:offerError}=await (supabase as any).from("offres").select("*").eq("id",formData.offre_id).single();
      if(offerError)throw offerError;
      if(!baseOffer)throw new Error("Offre sélectionnée introuvable");
      const formulas = Array.isArray(baseOffer.formules_configuration) ? baseOffer.formules_configuration : [];
      const selectedFormula = formulas.find((formula: any) => formula.code === formData.formule_code) || null;
      if (formulas.length === 0 || !selectedFormula) {
        throw new Error("Choisissez une formule explicitement configurée pour cette offre avant d’enregistrer le dossier. Aucun tarif générique ne sera appliqué.");
      }
      const sharedTariff = selectedFormula.utilise_tarif_commun === true;
      const offer: any = {
        ...baseOffer,
        formule_code: selectedFormula.code,
        formule_nom: selectedFormula.nom,
        gestion_type: selectedFormula.gestion_type ?? (sharedTariff ? baseOffer.gestion_type : null),
      };
      for (const key of ["montant_pi_par_ha", "montant_cash_par_ha", "mensualite_par_ha", "montant_total_par_ha", "duree_paiement_mois", "tranches_paiement"]) {
        if (selectedFormula[key] !== undefined && selectedFormula[key] !== null) offer[key] = selectedFormula[key];
        else if (sharedTariff) offer[key] = baseOffer[key] ?? null;
        else offer[key] = null;
      }
      const requiredFormulaValues = [
        ["paiement initial", offer.montant_pi_par_ha],
        ["coût total", offer.montant_total_par_ha ?? offer.montant_cash_par_ha],
        ["mensualité", offer.mensualite_par_ha],
        ["durée", offer.duree_paiement_mois],
      ] as const;
      const contractFormSnapshot = buildContractFormSnapshot(formData, pickOfferForContract(formData, baseOffer), promotionActive);
      const offerFamilyForContract = String(offer.famille_offre || "").toUpperCase();
      const offerCodeForContract = String(offer.code || "").toUpperCase();
      const supportedOfficialContractOffer = /PALMINVEST|TERRAPALM|PALMTERROIR/.test(offerFamilyForContract + " " + offerCodeForContract);
      const contractSignatureMode = String(formData.contract_signature_mode || (supportedOfficialContractOffer ? "online" : "paper_scan"));
      if ((offer.contrat_acquisition_requis || offer.contrat_accompagnement_requis) && supportedOfficialContractOffer) {
        if (contractSignatureMode === "online" && !formData.client_signature_data_url) {
          throw new Error("La signature électronique du client est obligatoire avant la génération du contrat.");
        }
        if (!contractFormSnapshot) {
          throw new Error("Le contrat officiel ne peut pas être généré : vérifiez la qualité juridique, la formule et la superficie du dossier.");
        }
        if (!formData.__generated_contract_id || formData.__generated_contract_fingerprint !== contractFormSnapshot.fingerprint || (contractSignatureMode === "online" && formData.__generated_signature_data_url !== formData.client_signature_data_url) || (contractSignatureMode === "paper_scan" && formData.__signed_contract_fingerprint !== contractFormSnapshot.fingerprint)) {
          throw new Error(contractSignatureMode === "paper_scan" ? "Générez le contrat officiel, faites-le signer sur papier, puis téléversez le PDF signé correspondant aux dernières informations du dossier." : "Générez le contrat officiel à partir des dernières informations avant de poursuivre vers la signature électronique.");
        }
      }
      const missingFormulaValues = requiredFormulaValues.filter(([, value]) => value === null || value === undefined || Number(value) <= 0);
      if (missingFormulaValues.length) {
        throw new Error("La formule " + selectedFormula.nom + " est incomplète dans Paramètres > Offres : " + missingFormulaValues.map(([label]) => label).join(", ") + ". Aucun tarif générique ne sera utilisé.");
      }
      const ha=Number(formData.superficie_prevue);
      // The client contract workflow currently enforces the échéancier mode in the DB.
      const modePaiement = "echeancier" as const;
      const prix=calculPrixEffectif(offer,promotionActive?[promotionActive as any]:[],{modePaiement,superficieHa:ha});
      const total=Math.round(Number(prix.montant_total_effectif||prix.montant_total_base||0)*ha);
      const paiementInitial=Math.round(Number(prix.pi_effectif||0)*ha);
      const mensualite=Math.round(Number(prix.mensualite_effective||0)*ha);
      const reduction=Math.round(Number(prix.reduction_montant||0)*ha);
      const external=!offer.necessite_foncier_client;
      const nomComplet=(String(formData.nom||"")+" "+String(formData.prenoms||"")).trim();
      const {data:client,error:clientError}=await offlineUpsert("clients",{id:stableClientId,
        offre_id:offer.id,commercial_id:formData.commercial_id||null,parcelle_id:null,type_client:external?"sans_terre":"avec_terre",type_client_foncier:external?"EXT":"OWN",
        type_personne:formData.type_personne||"personne_physique",
        has_referrer:!!formData.has_referrer,referrer_name_snapshot:formData.has_referrer?([formData.referrer_nom,formData.referrer_prenoms].map((v:any)=>String(v||"").trim()).filter(Boolean).join(" ")||formData.referrer_name_snapshot||null):null,referrer_identifier_snapshot:formData.has_referrer?(String(formData.referrer_identifier_snapshot||"").trim()||null):null,
        denomination_sociale:formData.denomination_sociale||null,nature_organisation_code:formData.nature_organisation_code||null,forme_juridique_code:formData.forme_juridique_code||null,
        numero_enregistrement:formData.numero_enregistrement||null,responsable_legal_nom:formData.responsable_legal_nom||null,responsable_legal_prenoms:formData.representant_prenoms||formData.responsable_legal_prenoms||null,responsable_legal_telephone:formData.representant_telephone||formData.telephone||null,
        nombre_membres:formData.nombre_membres?Number(formData.nombre_membres):null,
        nom:(formData.type_personne==="personne_morale"||formData.type_personne==="famille_informelle" ? (formData.denomination_sociale||"") : (formData.nom||"")),
        prenoms:formData.prenoms||formData.responsable_legal_prenoms||null,
        nom_complet:(formData.type_personne==="personne_morale"||formData.type_personne==="famille_informelle" ? (formData.denomination_sociale||nomComplet) : nomComplet),
        civilite:formData.civilite||null,date_naissance:formData.date_naissance||null,lieu_naissance:formData.lieu_naissance||null,nationalite:formData.nationalite||null,
        statut_marital:formData.statut_marital||null,type_piece:formData.type_piece||null,numero_piece:formData.numero_piece||null,date_delivrance_piece:formData.date_delivrance_piece||null,
        telephone:formData.telephone||"",telephone_indicatif:formData.telephone_indicatif||null,telephone_local:formData.telephone_local||null,
        whatsapp:formData.whatsapp||null,whatsapp_indicatif:formData.whatsapp_indicatif||null,whatsapp_local:formData.whatsapp_local||null,email:formData.email||null,
        domicile:formData.domicile||null,domicile_residence:formData.domicile||null,
        district_id:formData.district_id||null,region_id:formData.region_id||null,departement_id:formData.departement_id||null,sous_prefecture_id:formData.sous_prefecture_id||null,village_id:formData.village_id||null,
        localite:formData.domicile||null,
        metadata:{...(formData.metadata||{}),surface_contractuelle_ha:ha,informations_foncieres:buildLandInformation(formData,offer),...(formData.type_personne==="personne_morale"?{morale:{sigle:formData.sigle||null,date_creation:formData.date_creation||null,habilitation_type:formData.habilitation_type||null,habilitation_reference:formData.habilitation_reference||null,co_representant:formData.has_co_representant&&formData.co_representant_nom?{nom:formData.co_representant_nom,prenoms:formData.co_representant_prenoms||null,qualite:formData.co_representant_qualite||null,telephone:formData.co_representant_telephone||null}:null}}:{})},
        montant_total_contrat:total,
        mode_paiement:modePaiement,paiement_initial_montant:paiementInitial,mensualite_montant:mensualite,
        montant_promo_applique:reduction,promotion_id:prix.promotion_id||null,
        famille_offre:offer.famille_offre||null,
        formule_code:selectedFormula.code,
        formule_nom:selectedFormula.nom,
        parcours_code:offer.parcours_code||offer.code,
        statut:"actif",statut_global:"actif",contrat_acquisition_statut:offer.contrat_acquisition_requis?"a_signer":"non_requis",contrat_accompagnement_statut:offer.contrat_accompagnement_requis?"a_signer":"non_requis",
        created_by:currentUser.id,updated_by:currentUser.id,compte_actif:false,phase_actuelle:"pre_activation",total_hectares:ha
      });
      if(clientError||!client)throw clientError||new Error("Client non créé");



      // Le lien lead/prospect est finalisé APRÈS les médias et documents.
      // Ainsi un délai sur le lead ne coupe plus l'envoi des photos et ne laisse pas
      // un client à moitié enregistré.
      const identityUploadedPaths: Record<string, { path: string; bucket: string }> = {};
      let signedContractPath: string | null = null;
      if ((formData.type_personne || "personne_physique") === "personne_physique") {
      for (const [code, config] of Object.entries(IDENTITY_DOCUMENT_FIELDS)) {
        const existingPath = (client as any)[config.column];
        if (existingPath) identityUploadedPaths[code] = { path: existingPath, bucket: config.bucket };
      }
      if ((formData.type_personne||"personne_physique")==="personne_physique") for(const [field,column,bucket,docCode] of [
        ["photo_profil","photo_profil_url","photos-profils","client_photo_profil"],
        ["photo_piece_recto","fichier_piece_recto_url","pieces-identite","client_piece_recto"],
        ["photo_piece_verso","fichier_piece_verso_url","pieces-identite","client_piece_verso"]
      ] as const){
        const file=recoverFile(formData[field+"_file"],formData[field+"_preview"],field);
        if(!file)continue;
        const uploaded=await uploadFile(bucket,file,user.id+"/clients/"+client.id,"identity-"+field);
        if(!uploaded)throw new Error("Téléversement impossible : "+field);
        identityUploadedPaths[docCode] = { path: uploaded.path, bucket };
        if ((client as any)[column] !== uploaded.path) {
          const {error:mediaLinkError}=await offlineUpdate("clients",client.id,{[column]:uploaded.path});
          if(mediaLinkError)throw mediaLinkError;
        }
      }
      }


      const needsRepresentative=Boolean(formData.has_representant)||["personne_morale","famille_informelle"].includes(formData.type_personne);
      if(needsRepresentative){
        const {data:rep,error:repError}=await offlineUpsert("client_cotitulaires_mandataires",{
          id:stableUuid(stableClientId,"representant"),client_id:client.id,
          type_relation:formData.representant_type||(formData.type_personne==="personne_morale"?"representant_legal":"representant_principal"),
          lien_client:formData.representant_lien||null,civilite:formData.representant_civilite||null,
          nom:formData.representant_nom||formData.responsable_legal_nom,prenoms:formData.representant_prenoms||formData.responsable_legal_prenoms,
          date_naissance:formData.representant_date_naissance||null,lieu_naissance:formData.representant_lieu_naissance||null,
          nationalite:formData.representant_nationalite||null,type_piece:formData.representant_type_piece||null,
          numero_piece:formData.representant_numero_piece||null,date_delivrance_piece:formData.representant_date_delivrance||null,
          telephone_indicatif:formData.representant_telephone_indicatif||null,telephone_local:formData.representant_telephone_local||null,
          telephone:formData.representant_telephone||null,whatsapp_indicatif:formData.representant_whatsapp_indicatif||null,
          whatsapp_local:formData.representant_whatsapp_local||null,whatsapp:formData.representant_whatsapp||null,
          email:formData.representant_email||null,adresse:formData.representant_adresse||null,created_by:currentUser.id,updated_by:currentUser.id
        });
        if(repError||!rep)throw repError||new Error("Représentant du client non enregistré");
        for(const [field,column,bucket,code] of [
          ["representant_photo_profil","photo_profil_url","photos-profils","representant_photo_profil"],
          ["representant_piece_recto","piece_recto_url","pieces-identite","representant_piece_recto"],
          ["representant_piece_verso","piece_verso_url","pieces-identite","representant_piece_verso"],
        ] as const){
          const file=recoverFile(formData[field+"_file"],formData[field+"_preview"],field);
          let path=(rep as any)[column]||formData[field+"_path"]||null;
          if(file){
            const uploaded=await uploadFile(bucket,file,user.id+"/clients/"+client.id+"/representant","representant-"+field);
            if(!uploaded?.path)throw new Error("Téléversement impossible : "+field);
            path=uploaded.path;
            const {error:mediaLinkError}=await offlineUpdate("client_cotitulaires_mandataires",rep.id,{[column]:path});
            if(mediaLinkError)throw mediaLinkError;
          }
          if(!path)throw new Error("Pièce du représentant manquante : "+field);
          const {error:repDocError}=await offlineUpsert("documents_acquisition",{
            id:stableUuid(stableClientId,"document:"+code),client_id:client.id,type_document:code,code_document:code,
            categorie:"representant",obligatoire:true,source_contractuelle:null,fichier_url:path,statut:"en_attente",
            uploaded_by:currentUser.id,metadata:{offre_id:offer.id,parcours_code:offer.parcours_code||offer.code,storage_bucket:bucket}
          });
          if(repDocError)throw repDocError;
        }
      }

      // Les trois pièces d'identité sont gérées ici depuis leurs champs uniques
      // de l'étape Client. Elles ne doivent pas être répétées dans la configuration
      // des documents dynamiques ni téléversées une seconde fois.
      if ((formData.type_personne || "personne_physique") === "personne_physique") for (const [code, config] of Object.entries(IDENTITY_DOCUMENT_FIELDS)) {
        const uploaded = identityUploadedPaths[code];
        if (!uploaded?.path) throw new Error("Pièce d’identité manquante ou non téléversée : " + code);
        const { error: identityDocError } = await offlineUpsert("documents_acquisition", {
          id: stableUuid(stableClientId, "document:" + code),
          client_id: client.id, type_document: code, code_document: code, categorie: "identite",
          obligatoire: true, source_contractuelle: null, fichier_url: uploaded.path, statut: "en_attente",
          uploaded_by: currentUser.id,
          metadata: { offre_id: offer.id, parcours_code: offer.parcours_code || offer.code, storage_bucket: uploaded.bucket },
        });
        if (identityDocError) throw identityDocError;
      }

      const {data:docs,error:docsError}=await (supabase as any).from("offre_formulaire_documents").select("*").eq("offre_id",offer.id).eq("actif",true).order("ordre");
      if (docsError) throw docsError;
      if (!docs) throw new Error("Impossible de vérifier les pièces requises pour cette offre.");
      for(const doc of docs.filter((item: any) => !IDENTITY_DOCUMENT_FIELDS[item.code] && !REPRESENTATIVE_DOCUMENT_CODES.has(item.code) && item.code!=="procuration_representant")){
        if(!documentConditionActive(doc,formData,offer))continue;
        if(doc.obligatoire&&!hasDocumentFile(formData,doc.code))throw new Error("Pièce obligatoire manquante : "+doc.libelle);

        const identity = IDENTITY_DOCUMENT_FIELDS[doc.code];
        let file: File | null = null;
        let path = "";
        let storageBucket = "documents";
        if (identity) {
          const existing = identityUploadedPaths[doc.code];
          if (existing?.path) {
            path = existing.path;
            storageBucket = existing.bucket;
          } else {
            file = recoverFile(formData[identity.field+"_file"],formData[identity.field+"_preview"],identity.field);
            if (!file) continue;
            const uploaded = await uploadFile(identity.bucket,file,user.id+"/clients/"+client.id,"identity-"+identity.field);
            if (!uploaded) throw new Error("Téléversement impossible : "+doc.libelle);
            path = uploaded.path;
            storageBucket = identity.bucket;
            identityUploadedPaths[doc.code] = { path, bucket: identity.bucket };
            const {error:mediaLinkError}=await offlineUpdate("clients",client.id,{[identity.column]:path});
            if(mediaLinkError)throw mediaLinkError;
          }
        } else {
          file = recoverFile(formData["doc_"+doc.code+"_file"],formData["doc_"+doc.code+"_preview"],doc.code);
          if(!file)continue;
          const uploaded=await uploadFile("documents",file,user.id+"/clients/"+client.id+"/pieces","document-"+doc.code);
          if(!uploaded)throw new Error("Téléversement impossible : "+doc.libelle);
          path = uploaded.path;
        }
        const {error}=await offlineUpsert("documents_acquisition",{
          id: stableUuid(stableClientId, "document:"+doc.code),
          client_id:client.id,type_document:doc.code,code_document:doc.code,categorie:doc.categorie,obligatoire:doc.obligatoire,source_contractuelle:doc.source_contractuelle,
          fichier_url:path,statut:"en_attente",uploaded_by:user.id,
          metadata:{offre_id:offer.id,parcours_code:offer.parcours_code||offer.code,storage_bucket:storageBucket}
        });
        if(error)throw error;
      }

      const {data:contracts,error:contractsError}=await (supabase as any).from("offre_formulaire_contrats").select("*").eq("offre_id",offer.id).eq("actif",true);
      if (contractsError) throw contractsError;
      if (!contracts) throw new Error("Impossible de vérifier les contrats requis pour cette offre.");
      if (contractSignatureMode === "paper_scan" && contracts.length === 0) {
        const key = "contrat_signe_client";
        const file = recoverFile(formData[key+"_file"],formData[key+"_preview"],key);
        if (!file) throw new Error("Veuillez joindre le contrat signé.");
        if (file.type !== "application/pdf" && !file.name.toLowerCase().endsWith(".pdf")) throw new Error("Le contrat signé doit être téléversé au format PDF.");
        const uploaded = await uploadFile("documents",file,user.id+"/clients/"+client.id+"/contrats","contrat-signe-client");
        if (!uploaded?.path) throw new Error("Téléversement du contrat signé impossible.");
        signedContractPath = uploaded.path;
        const {error:contractDocError}=await offlineUpsert("documents_acquisition",{
          id:stableUuid(stableClientId,"contract:contrat_signe_client"),client_id:client.id,
          type_document:key,code_document:key,categorie:"contrat",obligatoire:true,
          source_contractuelle:key,fichier_url:uploaded.path,statut:"signe",uploaded_by:currentUser.id,
          metadata:{offre_id:offer.id,parcours_code:offer.parcours_code||offer.code,nom_contrat:"Contrat signé",storage_bucket:"documents"}
        });
        if(contractDocError) throw contractDocError;
      }
      for(const contract of contracts){
        const key="contrat_"+contract.type_contrat;
        const file = contractSignatureMode === "paper_scan"
          ? recoverFile(formData[key+"_file"],formData[key+"_preview"],key)
          : null;
        if(contractSignatureMode === "paper_scan" && contract.obligatoire && !file){
          throw new Error("Le contrat signé obligatoire doit être téléversé : "+(contract.type_contrat||"contrat"));
        }
        if(file){
          if (file.type !== "application/pdf" && !file.name.toLowerCase().endsWith(".pdf")) throw new Error("Le contrat signé doit être téléversé au format PDF.");
          const uploaded=await uploadFile("documents",file,user.id+"/clients/"+client.id+"/contrats","contrat-"+contract.type_contrat);
          if(!uploaded?.path)throw new Error("Upload contrat impossible");
          signedContractPath = uploaded.path;
          const {error:contractDocError}=await offlineUpsert("documents_acquisition",{
            id: stableUuid(stableClientId, "contract:"+contract.type_contrat),
            client_id:client.id,type_document:contract.type_contrat,code_document:contract.type_contrat,
            categorie:"contrat",obligatoire:!!contract.obligatoire,source_contractuelle:contract.source_document||contract.type_contrat,
            fichier_url:uploaded.path,statut:"en_attente",uploaded_by:user.id,
            metadata:{offre_id:offer.id,parcours_code:offer.parcours_code||offer.code,nom_contrat:contract.type_contrat==="accompagnement_agricole"?"Contrat d’accompagnement agricole":contract.type_contrat==="contrat_acquisition_client"?"Contrat d’acquisition":contract.type_contrat,source_document:contract.source_document||null,storage_bucket:"documents"}
          });
          if(contractDocError)throw contractDocError;
        }
        const {error:contractStatusError}=await offlineUpdate("clients",client.id,{
          [contract.type_contrat==="contrat_acquisition_client"?"contrat_acquisition_statut":"contrat_accompagnement_statut"]:file ? "signe" : "a_preparer"
        });
        if(contractStatusError)throw contractStatusError;
      }

      // Conserver les liens du dossier d'origine sans fabriquer de lead pour un prospect autonome.
      const convertedAt=new Date().toISOString();
      if(formData.lead_id){
        const {error:leadError}=await offlineUpdate("leads",formData.lead_id,{client_id:client.id,statut:"converti",etape_pipeline:"converti",converti_at:convertedAt,updated_at:convertedAt});
        if(leadError) throw leadError;
        if (formData.prospect_id) {
          const {error:prospectError}=await offlineUpdate("prospects",formData.prospect_id,{client_id:client.id,statut:"converti",converted_client_at:convertedAt,updated_at:convertedAt});
          if(prospectError) throw prospectError;
        }
      } else if(formData.prospect_id) {
        const {error:prospectError}=await offlineUpdate("prospects",formData.prospect_id,{client_id:client.id,statut:"converti",converted_client_at:convertedAt,updated_at:convertedAt});
        if(prospectError) throw prospectError;
      }

      window.localStorage.removeItem(`agricapital:client-draft:${currentUser.id}`);
      setBrouillonId(null);
      pendingSubmitRetryRef.current = false;
      const savedOffline = !navigator.onLine || queuedMutationCountRef.current > queuedBeforeSubmit;
      let contractWorkflowNotice = "";
      if (formData.__generated_contract_id && !savedOffline && (contractSignatureMode === "online" || signedContractPath)) {
        try {
          const { data: linked, error: linkError } = await supabase.functions.invoke("contract-workflow", {
            body: { action: "link_client", id: formData.__generated_contract_id, client_id: client.id, signature_mode: contractSignatureMode, signed_contract_path: signedContractPath },
          });
          if (linkError) throw linkError;
          if (linked?.error) throw new Error(linked.error);
          if (contractSignatureMode === "paper_scan") {
            const { data: submitted, error: submitError } = await supabase.functions.invoke("contract-workflow", {
              body: { action: "submit", id: formData.__generated_contract_id },
            });
            if (submitError) throw submitError;
            if (submitted?.error) throw new Error(submitted.error);
            contractWorkflowNotice = " Le contrat papier signé a été relié au client et transmis au circuit de validation.";
          } else {
            contractWorkflowNotice = " Le contrat complet est relié au client. Il est prêt pour la signature électronique dans le module Contrats.";
          }
        } catch (contractError: any) {
          contractWorkflowNotice = " Le client est enregistré, mais le contrat généré reste à traiter dans le module Contrats : " + (contractError?.message || "liaison à reprendre.");
        }
      } else if (formData.__generated_contract_id && savedOffline) {
        contractWorkflowNotice = " Le contrat généré reste en attente de synchronisation et de liaison au client.";
      }
      toast({title:savedOffline ? "Dossier conservé — synchronisation en attente" : "Client enregistré",description:(savedOffline ? "Le dossier, les pièces et les liens sont conservés localement. La synchronisation reprendra automatiquement sans actualisation dès que le serveur sera disponible." : "Le dossier Client et son parcours ont été enregistrés dans la base.") + contractWorkflowNotice});
      setSyncState(savedOffline ? "queued" : "synced");
      navigate(!savedOffline && formData.__generated_contract_id && contractSignatureMode === "online" ? `/contracts?contractId=${encodeURIComponent(formData.__generated_contract_id)}` : "/clients");
    }catch(error:any){
      const message = String(error?.message || getSafeErrorMessage(error) || "");
      const statusCode = Number(error?.status || error?.statusCode || error?.cause?.status || 0);
      const retryable = !navigator.onLine || statusCode >= 500 || /timeout|temporarily unavailable|network|failed to fetch|connection|gateway|warp server|thread killed|502|503|504|server error|upload|téléversement impossible|storage/i.test(message);
      if (retryable && retryAttempt < 4) {
        pendingSubmitRetryRef.current = false;
        setSyncState("queued");
        if (retryAttempt === 0) toast({title:"Dossier conservé",description:"Le serveur répond difficilement. Votre dossier reste sauvegardé et une nouvelle tentative automatique va être effectuée sans actualiser la page."});
        window.setTimeout(() => { void submit(retryAttempt + 1); }, Math.min(15000, 1800 * Math.pow(2, retryAttempt)));
      } else {
        pendingSubmitRetryRef.current = retryable;
        setSyncState(retryable ? "queued" : "error");
        toast({variant:"destructive",title:retryable ? "Dossier conservé — reprise en attente" : "Erreur d’enregistrement",description:retryable ? "Vos informations restent dans le brouillon. Une nouvelle tentative sera lancée automatiquement sans actualiser la page." : getSafeErrorMessage(error)});
      }
    }finally{
      submitInFlightRef.current = false;
      setSaving(false);
    }
  };

  const saveExistingRecord=async()=>{
    if(!existingRecord||!existingClientId||!user?.id||!canEditExisting)return;
    setSaving(true);
    try{
      const savedSnapshot = existingRecord.snapshot || existingRecord.acquisition?.offre_snapshot || existingRecord.client.offre_snapshot || {};
      const offer:any = existingRecord.offer || savedSnapshot.offer || {
        id: existingRecord.client.offre_id, nom: existingRecord.client.formule_nom || "Offre enregistrée",
      };
      const typePersonne=formData.type_personne||existingRecord.client.type_personne||"personne_physique";
      // Les prix d'une fiche existante proviennent exclusivement de l'instantané
      // contractuel de la souscription, jamais du catalogue vivant.
      const historicalOffer:any = savedSnapshot.offer || offer;
      const historicalFormulaList = Array.isArray(historicalOffer?.formules_configuration) ? historicalOffer.formules_configuration : [];
      const selectedFormula = historicalFormulaList.find((item:any) => item?.code === formData.formule_code)
        || (savedSnapshot.formula?.code === formData.formule_code ? savedSnapshot.formula.configuration : null);
      const contractSurface = Number(formData.superficie_prevue);
      if (!Number.isFinite(contractSurface) || contractSurface <= 0) throw new Error("Renseignez une superficie contractuelle valide avant l’enregistrement.");
      if (!selectedFormula) throw new Error("La formule choisie ne figure pas dans l’instantané de la souscription. Aucun tarif du catalogue actuel ne sera appliqué.");
      const originalFormulaCode = savedSnapshot.formula?.code || existingRecord.client.formule_code || "";
      const sameHistoricalFormula = formData.formule_code === originalFormulaCode;
      const historicalContract:any = savedSnapshot.contract || {};
      const originalSurface = Number(historicalContract.superficie_ha || existingRecord.acquisition?.superficie_ha || existingRecord.client.superficie_ha || existingRecord.client.total_hectares || 0);
      const historicalFormula:any = savedSnapshot.formula?.configuration || selectedFormula;
      const historicalUnit = (snapshotValue:any, clientValue:any, totalValue:any, formulaValue:any) => {
        const direct = Number(snapshotValue ?? clientValue ?? 0);
        if (direct > 0) return direct;
        const formula = Number(formulaValue ?? 0);
        if (formula > 0) return formula;
        const total = Number(totalValue || 0);
        return originalSurface > 0 && total > 0 ? total / originalSurface : 0;
      };
      const paymentMonths = Number(sameHistoricalFormula
        ? (historicalContract.duree_paiement_mois ?? existingRecord.client.duree_paiement_mois ?? historicalFormula.duree_paiement_mois ?? selectedFormula.duree_paiement_mois)
        : selectedFormula.duree_paiement_mois);
      const formulaTotalPerHa = Number(historicalFormula.montant_total_par_ha ?? historicalFormula.montant_cash_par_ha ?? 0);
      const formulaMonthlyPerHa = Number(historicalFormula.mensualite_par_ha ?? 0);
      const formulaInitialPerHa = Number(historicalFormula.montant_pi_par_ha ?? Math.max(0, formulaTotalPerHa - formulaMonthlyPerHa * paymentMonths));
      const totalPerHa = sameHistoricalFormula
        ? historicalUnit(historicalContract.montant_total_par_ha, existingRecord.client.montant_total_par_ha, existingRecord.client.montant_total_contrat, formulaTotalPerHa)
        : Number(selectedFormula.montant_total_par_ha ?? selectedFormula.montant_cash_par_ha ?? 0);
      const initialPerHa = sameHistoricalFormula
        ? historicalUnit(historicalContract.montant_pi_par_ha, existingRecord.client.montant_pi_par_ha, existingRecord.client.paiement_initial_montant, formulaInitialPerHa)
        : Number(selectedFormula.montant_pi_par_ha ?? 0);
      const monthlyPerHa = sameHistoricalFormula
        ? historicalUnit(historicalContract.mensualite_par_ha, existingRecord.client.mensualite_par_ha, existingRecord.client.mensualite_montant, formulaMonthlyPerHa)
        : Number(selectedFormula.mensualite_par_ha ?? 0);
      if (![totalPerHa, initialPerHa, monthlyPerHa, paymentMonths].every(Number.isFinite) || totalPerHa <= 0 || initialPerHa < 0 || monthlyPerHa <= 0 || paymentMonths <= 0) {
        throw new Error("Les prix historiques de la formule sont incomplets. La fiche n'a pas été modifiée afin de protéger le contrat.");
      }
      const recalculatedTerms = recalculateContract({ surface: 1, total: totalPerHa, initial: initialPerHa, monthly: monthlyPerHa }, contractSurface);
      const contractTotal = recalculatedTerms.total;
      const contractInitial = recalculatedTerms.initial;
      const contractMonthly = recalculatedTerms.monthly;
      const contractDurationDays = paymentMonths * 30;
      const selectedOffer:any = { ...historicalOffer, formule_code: selectedFormula.code, formule_nom: selectedFormula.nom, gestion_type: selectedFormula.gestion_type || historicalOffer?.gestion_type || null };
      const updatedSnapshot = {
        ...savedSnapshot, offer: historicalOffer,
        formula: { nom: selectedFormula.nom, code: selectedFormula.code, configuration: selectedFormula },
        contract: {
          ...historicalContract, superficie_ha: contractSurface, montant_pi_par_ha: initialPerHa,
          montant_pi_total: contractInitial, paiement_initial_montant: contractInitial,
          montant_total_par_ha: totalPerHa, montant_total_contrat: contractTotal,
          mensualite_par_ha: monthlyPerHa, mensualite_montant: contractMonthly,
          duree_paiement_mois: paymentMonths, jours_contrat_total: contractDurationDays,
          taux_journalier_ha: contractMonthly / contractSurface / 30,
          echeancier: selectedFormula.tranches_paiement || historicalContract.echeancier || [],
        },
        snapshot_at: new Date().toISOString(),
      };
      const organisationOrFamily=typePersonne==="personne_morale"||typePersonne==="famille_informelle";
      const displayName=organisationOrFamily?(formData.denomination_sociale||existingRecord.client.denomination_sociale||formData.nom_complet||""):(formData.nom||"");
      const payload:any={type_personne:typePersonne,denomination_sociale:formData.denomination_sociale||null,
        nature_organisation_code:formData.nature_organisation_code||null,forme_juridique_code:formData.forme_juridique_code||null,
        numero_enregistrement:formData.numero_enregistrement||null,responsable_legal_nom:formData.responsable_legal_nom||null,
        responsable_legal_prenoms:formData.responsable_legal_prenoms||null,responsable_legal_telephone:formData.telephone||null,
        nombre_membres:formData.nombre_membres?Number(formData.nombre_membres):null,
        nom:displayName,
        prenoms:formData.prenoms||formData.responsable_legal_prenoms||"",nom_complet:organisationOrFamily?displayName:[formData.nom,formData.prenoms].filter(Boolean).join(" ").trim(),
        civilite:formData.civilite||null,date_naissance:formData.date_naissance||null,lieu_naissance:formData.lieu_naissance||null,
        nationalite:formData.nationalite||null,statut_marital:formData.statut_marital||null,type_piece:formData.type_piece||null,numero_piece:formData.numero_piece||null,
        date_delivrance_piece:formData.date_delivrance_piece||null,telephone:formData.telephone||"",
        telephone_indicatif:formData.telephone_indicatif||null,telephone_local:formData.telephone_local||null,
        whatsapp:formData.whatsapp||null,whatsapp_indicatif:formData.whatsapp_indicatif||null,whatsapp_local:formData.whatsapp_local||null,
        email:formData.email||null,domicile:formData.domicile||formData.domicile_residence||null,
        domicile_residence:formData.domicile||formData.domicile_residence||null,
        metadata:{...(existingRecord.client.metadata||{}),informations_foncieres:buildLandInformation(formData,selectedOffer)},
        offre_snapshot:updatedSnapshot,
        offre_id:existingRecord.client.offre_id || selectedOffer?.id || null,
        offre_code:selectedOffer?.code || existingRecord.client.offre_code || null,
        offre_nom:selectedOffer?.nom || existingRecord.client.offre_nom || null,
        famille_offre:selectedOffer?.famille_offre || existingRecord.client.famille_offre || null,
        formule_code:formData.formule_code,
        formule_nom:selectedFormula.nom || formData.formule_nom || formData.formule_code,
        gestion_type:selectedFormula.gestion_type || selectedOffer?.gestion_type || null,
        superficie_ha:contractSurface,total_hectares:contractSurface,
        montant_total_contrat:contractTotal,paiement_initial_montant:contractInitial,montant_pi_total:contractInitial,
        mensualite_montant:contractMonthly,duree_paiement_mois:paymentMonths,
        jours_contrat_total:contractDurationDays,
        montant_total_par_ha:totalPerHa,montant_pi_par_ha:initialPerHa,mensualite_par_ha:monthlyPerHa,
        taux_journalier_ha:contractSurface > 0 ? contractMonthly / contractSurface / 30 : 0,
        echeancier:selectedFormula.tranches_paiement || historicalContract.echeancier || [],
        mode_paiement:formData.mode_paiement || existingRecord.client.mode_paiement || "echeancier",
        district_id:formData.district_id||null,region_id:formData.region_id||null,
        departement_id:formData.departement_id||null,sous_prefecture_id:formData.sous_prefecture_id||null,village_id:formData.village_id||null,
         contrat_acquisition_statut:formData.contrat_contrat_acquisition_client_statut||existingRecord.client.contrat_acquisition_statut||"a_preparer",
         contrat_accompagnement_statut:formData.contrat_accompagnement_agricole_statut||existingRecord.client.contrat_accompagnement_statut||"a_preparer",
         updated_by:user.id,updated_at:new Date().toISOString()};
      // Ne pas inclure commercial_id dans UPDATE si l’affectation n’a pas changé :
      // le trigger SQL revalide toute colonne incluse et peut bloquer une fiche historique
      // dont le commercial a depuis été désactivé. Une nouvelle affectation reste validée par la DB.
      const selectedCommercialId = formData.commercial_id || null;
      const previousCommercialId = existingRecord.client.commercial_id || null;
      if (selectedCommercialId && selectedCommercialId !== previousCommercialId) {
        payload.commercial_id = selectedCommercialId;
      }
      payload.has_referrer = !!formData.has_referrer;
      payload.referrer_name_snapshot = formData.has_referrer ? ([formData.referrer_nom, formData.referrer_prenoms].map((v: any) => String(v || "").trim()).filter(Boolean).join(" ") || formData.referrer_name_snapshot || null) : null;
      payload.referrer_identifier_snapshot = formData.has_referrer ? (String(formData.referrer_identifier_snapshot || "").trim() || null) : null;
      if (!formData.has_referrer) payload.referrer_client_id = null;
      for(const [field,column,bucket] of [["photo_profil","photo_profil_url","photos-profils"],["photo_piece_recto","fichier_piece_recto_url","pieces-identite"],["photo_piece_verso","fichier_piece_verso_url","pieces-identite"]] as const){
        const file=recoverFile(formData[field+"_file"],formData[field+"_preview"],field);
        if(file){const uploaded=await uploadFile(bucket,file,user.id+"/clients/"+existingClientId,"identity-"+field);if(!uploaded)throw new Error("Téléversement impossible : "+field);payload[column]=uploaded.path;}
      }
      const needsRepresentative=Boolean(formData.has_representant)||["personne_morale","famille_informelle"].includes(typePersonne);
      if(needsRepresentative){
        const representativePayload:any={
          client_id:existingClientId,type_relation:formData.representant_type||(typePersonne==="personne_morale"?"representant_legal":"representant_principal"),
          lien_client:formData.representant_lien||null,civilite:formData.representant_civilite||null,
          nom:String(formData.representant_nom||formData.responsable_legal_nom||"").trim(),
          prenoms:formData.representant_prenoms||formData.responsable_legal_prenoms||null,
          date_naissance:formData.representant_date_naissance||null,lieu_naissance:formData.representant_lieu_naissance||null,
          nationalite:formData.representant_nationalite||null,type_piece:formData.representant_type_piece||null,
          numero_piece:formData.representant_numero_piece||null,date_delivrance_piece:formData.representant_date_delivrance||null,
          telephone_indicatif:formData.representant_telephone_indicatif||null,telephone_local:formData.representant_telephone_local||null,
          telephone:formData.representant_telephone||null,whatsapp_indicatif:formData.representant_whatsapp_indicatif||null,
          whatsapp_local:formData.representant_whatsapp_local||null,whatsapp:formData.representant_whatsapp||null,
          email:formData.representant_email||null,adresse:formData.representant_adresse||null,
          actif:true,updated_by:user.id,updated_at:new Date().toISOString()
        };
        if(!representativePayload.nom||!representativePayload.prenoms) throw new Error("Le nom et les prénoms du représentant sont obligatoires.");
        const representativeId=existingRecord.representative?.id||stableUuid(existingClientId,"representative");
        if(existingRecord.representative?.id){
          const {error:representativeError}=await offlineUpdate("client_cotitulaires_mandataires",representativeId,representativePayload);
          if(representativeError) throw representativeError;
        }else{
          const {error:representativeError}=await offlineUpsert("client_cotitulaires_mandataires",{...representativePayload,id:representativeId,created_by:user.id,created_at:new Date().toISOString()});
          if(representativeError) throw representativeError;
        }
        for(const [field,column,bucket,code] of [
          ["representant_photo_profil","photo_profil_url","photos-profils","representant_photo_profil"],
          ["representant_piece_recto","piece_recto_url","pieces-identite","representant_piece_recto"],
          ["representant_piece_verso","piece_verso_url","pieces-identite","representant_piece_verso"],
        ] as const){
          const file=recoverFile(formData[field+"_file"],formData[field+"_preview"],field);
          let path=(existingRecord.representative as any)?.[column]||formData[field+"_path"]||null;
          if(file){
            const uploaded=await uploadFile(bucket,file,user.id+"/clients/"+existingClientId+"/representant","representant-"+field);
            if(!uploaded?.path)throw new Error("Téléversement impossible : "+field);
            path=uploaded.path;
            const {error:mediaError}=await offlineUpdate("client_cotitulaires_mandataires",representativeId,{[column]:path});
            if(mediaError)throw mediaError;
          }
          if(!path)throw new Error("Pièce du représentant manquante : "+field);
          const {error:docError}=await offlineUpsert("documents_acquisition",{
            id:stableUuid(existingClientId,"document:"+code),client_id:existingClientId,
            type_document:code,code_document:code,categorie:"representant",obligatoire:true,
            source_contractuelle:null,fichier_url:path,statut:"en_attente",uploaded_by:user.id,
            metadata:{offre_id:offer.id,parcours_code:offer.parcours_code||offer.code,storage_bucket:bucket}
          });
          if(docError)throw docError;
        }
      }else if(existingRecord.representative?.id){
        const {error:representativeError}=await offlineUpdate("client_cotitulaires_mandataires",existingRecord.representative.id,{actif:false,updated_by:user.id,updated_at:new Date().toISOString()});
        if(representativeError) throw representativeError;
      }
      for(const key of Object.keys(formData).filter((item)=>item.endsWith("_file"))){
        const base=key.slice(0,-5);
        if(["photo_profil","photo_piece_recto","photo_piece_verso"].includes(base)) continue;
        const file=recoverFile(formData[key],formData[base+"_preview"],base);
        if(!file) continue;
        const isContract=base.startsWith("contrat_");
        const code=isContract?base.slice("contrat_".length):base.startsWith("doc_")?base.slice("doc_".length):base;
        const bucket="documents";
        const uploaded=await uploadFile(bucket,file,user.id+"/clients/"+existingClientId+"/documents",base);
        if(!uploaded) throw new Error("Téléversement impossible : "+base);
        const existingDocument=await (supabase as any).from("documents_acquisition").select("id").eq("client_id",existingClientId).eq("code_document",code).order("created_at",{ascending:false}).limit(1).maybeSingle();
        if(existingDocument.error) throw existingDocument.error;
        const documentId=existingDocument.data?.id||stableUuid(existingClientId,"document:"+code);
        const {error:documentSaveError}=await offlineUpsert("documents_acquisition",{
          id:documentId,client_id:existingClientId,type_document:code,code_document:code,
          categorie:isContract?"contrat":"document",obligatoire:false,source_contractuelle:isContract?code:null,
          fichier_url:uploaded.path,statut:"en_attente",uploaded_by:user.id,
          metadata:{source_formulaire:"acquisition_multi_etapes",storage_bucket:bucket,offre_id:offer.id}
        });
        if(documentSaveError) throw documentSaveError;
        updateFormData({[base+"_file"]:null,[base+"_preview"]:uploaded.path});
      }
      const {error:clientError}=await offlineUpdate("clients",existingClientId,payload);
      if(clientError)throw clientError;
      if(existingAcquisitionId){
        const {error:acquisitionError}=await offlineUpdate("acquisitions",existingAcquisitionId,{
          offre_id:existingRecord.acquisition?.offre_id || selectedOffer?.id || null,
          offre_code:selectedOffer?.code || existingRecord.acquisition?.offre_code || null,
          offre_nom:selectedOffer?.nom || existingRecord.acquisition?.offre_nom || null,
          famille_offre:selectedOffer?.famille_offre || existingRecord.acquisition?.famille_offre || null,
          formule_code:selectedFormula.code,formule_nom:selectedFormula.nom,
          gestion_type:selectedFormula.gestion_type || selectedOffer?.gestion_type || null,
          superficie_ha:contractSurface,montant_pi_par_ha:initialPerHa,montant_pi_total:contractInitial,
          montant_total_par_ha:totalPerHa,montant_total_contrat:contractTotal,
          mensualite_par_ha:monthlyPerHa,mensualite_montant:contractMonthly,
          duree_paiement_mois:paymentMonths,mode_paiement:payload.mode_paiement,
          echeancier:selectedFormula.tranches_paiement || historicalContract.echeancier || [],
          offre_snapshot:updatedSnapshot,updated_at:new Date().toISOString(),
        });
        if(acquisitionError)throw acquisitionError;
      }
      toast({title:"Enregistré",description:"Les prix historiques sont conservés et les montants ont été recalculés selon la superficie."});
      setEditExisting(false);
    }catch(error:any){toast({variant:"destructive",title:"Modification impossible",description:getSafeErrorMessage(error)});}
    finally{setSaving(false);}
  };

  const autoResumeAttempted = useRef(false);
  useEffect(() => {
    const resumePendingSubmission = () => {
      if (!pendingSubmitRetryRef.current || !navigator.onLine || submitInFlightRef.current || saving || draftLoading || loadingSteps) return;
      if (!brouillonId || current !== activeSteps.length - 1) return;
      if (!formData.contrat_lu || !formData.documents_authentiques || !formData.autorisation_donnees) return;
      pendingSubmitRetryRef.current = false;
      void submit(0);
    };
    window.addEventListener("online", resumePendingSubmission);
    return () => window.removeEventListener("online", resumePendingSubmission);
  }, [saving, draftLoading, loadingSteps, brouillonId, current, activeSteps.length, formData]);

  useEffect(() => {
    if (autoResumeAttempted.current || draftLoading || loadingSteps || saving || !user || !brouillonId) return;
    if (!formData.offre_id || current !== activeSteps.length - 1) return;
    if (!formData.contrat_lu || !formData.documents_authentiques || !formData.autorisation_donnees) return;
    const requiredIdentityReady = (formData.type_personne || "personne_physique") === "personne_physique"
      ? ["photo_profil", "photo_piece_recto", "photo_piece_verso"].every((field) => Boolean(formData[field+"_file"] || formData[field+"_preview"]))
      : ["representant_photo_profil", "representant_piece_recto", "representant_piece_verso"].every((field) => Boolean(formData[field+"_file"] || formData[field+"_preview"] || formData[field+"_path"]));
    if (!requiredIdentityReady) return;
    autoResumeAttempted.current = true;
    const timer = window.setTimeout(() => { void submit(); }, 900);
    return () => window.clearTimeout(timer);
  }, [draftLoading, loadingSteps, saving, user, brouillonId, formData, current, activeSteps.length]);

  const renderStep=()=>{
    if(!step)return <Etape0Offre formData={formData} updateFormData={updateFormData} contractReadOnly={Boolean(recordId && !editExisting)} allowPromotions={!recordId} />;
    switch(step.code){
      case "offre":return <Etape0Offre formData={formData} updateFormData={updateFormData} contractReadOnly={Boolean(recordId && !editExisting)} allowPromotions={!recordId} />;
      case "client":return <EtapeClientDynamique formData={formData} updateFormData={updateFormData}/>;
      case "parcelle":return <EtapeParcelleDynamique formData={formData} updateFormData={updateFormData}/>;
      case "cotitulaire":return <EtapeRepresentantDynamique formData={formData} updateFormData={updateFormData}/>;
      case "documents":return <EtapeDocumentsContratsDynamiques formData={formData} updateFormData={updateFormData} showIdentityAndContracts={false} showSignedContract={false} showAdditionalDocuments={true} promotionActive={promotionActive}/>;
      case "confirmation":return <EtapeConfirmationDossier formData={formData} updateFormData={updateFormData} promotionActive={promotionActive}/>;
      default:return <Etape0Offre formData={formData} updateFormData={updateFormData} contractReadOnly={Boolean(recordId && !editExisting)} allowPromotions={!recordId} />;
    }
  };

  const last=current===activeSteps.length-1&&activeSteps.length>0;
  const pageBody = <div className="client-acquisition-page mx-auto w-full min-w-0 max-w-7xl space-y-1 overflow-x-clip px-2 pt-0 sm:space-y-2 sm:px-4">
    <div data-client-page-header className="client-acquisition-sticky-header space-y-1 rounded-xl bg-muted/20 px-1 pb-1 pt-1">
      <div className="flex min-w-0 items-center justify-between gap-2"><div className="min-w-0"><h1 className="truncate text-lg font-bold leading-tight sm:text-2xl">{recordId?(existingRecord?.client?.nom_complet||"Fiche client"):"Nouveau Client"}</h1>{!recordId&&!publicMode&&<SyncStatusBadge state={syncState} className="mt-1"/>}</div>{recordId&&!editExisting&&canEditExisting&&<Button type="button" onClick={()=>setEditExisting(true)}>Modifier</Button>}</div>
    <nav data-client-step-nav aria-label="Étapes du dossier" className="w-full min-w-0 rounded-xl border bg-background p-1 sm:p-1.5">
      <div className="grid min-w-0 gap-1" style={{gridTemplateColumns:`repeat(${activeSteps.length}, minmax(0, 1fr))`}}>
        {activeSteps.map((s,i)=>{const Icon=STEP_ICONS[s.code]||FileText;const active=i===current;return <button key={s.code} type="button" className={`flex min-h-11 min-w-0 w-full items-center justify-center gap-2 rounded-lg border px-1 py-1.5 text-center transition-colors sm:min-h-[58px] sm:justify-start sm:px-2 sm:py-2 sm:text-left ${active?"border-primary bg-primary/10 text-primary shadow-sm":"border-border bg-muted/20 text-foreground hover:bg-muted/50"}`} title={s.titre} aria-label={`Étape ${i+1}: ${s.titre}`} aria-current={active?"step":undefined} onClick={()=>{if(recordId||i<=current)setCurrent(i);}}>
          <span className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-full ${active?"bg-primary text-primary-foreground":"bg-background text-muted-foreground"}`}><Icon className="h-4 w-4"/></span>
          <span className="hidden min-w-0 flex-1 sm:block"><span className="block text-[9px] font-semibold uppercase tracking-wide opacity-70">Étape {i+1}</span><span className="block line-clamp-2 break-words text-xs font-semibold leading-tight">{s.titre}</span></span>
        </button>})}
      </div>
      </nav>
    </div>
    <Card className="min-w-0 overflow-hidden rounded-xl p-1.5 shadow-sm sm:p-3">{draftLoading||loadingSteps?<div className="p-8 text-center"><Loader2 className="mx-auto animate-spin"/></div>:<fieldset disabled={Boolean(recordId&&!editExisting)} className="min-w-0">{renderStep()}</fieldset>}</Card>
    <div data-client-form-actions className="flex flex-row items-center justify-between gap-2 rounded-xl border-t bg-background/95 py-2"><Button className="shrink-0" variant="outline" onClick={()=>recordId&&editExisting?setEditExisting(false):navigate(-1)} disabled={saving||draftLoading||loadingSteps}>Annuler</Button>
      <div className="flex min-w-0 flex-1 flex-nowrap justify-end gap-2">{!recordId&&<Button className="min-w-0 flex-1 sm:flex-none" variant="outline" onClick={()=>setCurrent(v=>Math.max(0,v-1))} disabled={current===0||saving||draftLoading||loadingSteps}><ChevronLeft className="mr-2 h-4 w-4"/>Précédent</Button>}
      {!last?<Button className="min-w-0 flex-1 sm:flex-none" onClick={next} disabled={saving||draftLoading||loadingSteps}>Suivant<ChevronRight className="ml-2 h-4 w-4"/></Button>:recordId?(editExisting?<Button className="min-w-0 flex-1 sm:flex-none" onClick={()=>void saveExistingRecord()} disabled={saving||draftLoading}>{saving?"Enregistrement…":"Enregistrer"}</Button>:<Button className="min-w-0 flex-1 sm:flex-none" variant="outline" onClick={()=>navigate(-1)}>Fermer</Button>):<Button className="min-w-0 flex-1 sm:flex-none" onClick={()=>void submit()} disabled={saving||draftLoading}>{saving?"Enregistrement…":publicMode?"Soumettre":"Enregistrer"}</Button>}</div>
    </div>
  </div>;
  if (publicMode) {
    return <main className="min-h-dvh bg-muted/30 px-2 py-1 sm:px-4 sm:py-2">
      <header className="mb-1 flex justify-center"><img src="/images/Logo%20%20AgriCapital%20-360%C2%B0.png?v=20261023-official" alt="AgriCapital" className="h-9 w-auto"/></header>
      {publicDone ? <div className="mx-auto max-w-xl rounded-lg border bg-background px-4 py-10 text-center"><CheckCircle2 className="mx-auto h-10 w-10 text-primary"/><h2 className="mt-3 text-lg font-semibold">Votre dossier a été transmis</h2>{publicDone.identifier&&<p className="mt-2 text-sm font-medium">{publicDone.identifier}</p>}</div> : pageBody}
    </main>;
  }
  return <ProtectedRoute requiredPermission={recordId ? "clients.view" as any : PERMISSIONS.CREATE_ACQUISITION}><MainLayout>{pageBody}</MainLayout></ProtectedRoute>;
};
export default NouvelleAcquisition;