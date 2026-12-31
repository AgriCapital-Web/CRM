import { analyzeIdentityImage } from "@/lib/localIdOcr";
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate } from "react-router-dom";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { useToast } from "@/hooks/use-toast";
import { supabase } from "@/integrations/supabase/client";

import { User, Mail, Phone, Briefcase, FileText, AtSign, UserRound, FileImage, Loader2, CheckCircle2 } from "lucide-react";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import { getSafeErrorMessage } from "@/lib/safeError";
import RoleGeographyFields from "@/components/common/RoleGeographyFields";
import SignaturePad from "@/components/common/SignaturePad";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { SERVICE_PROVIDER_CONTRACTS, isServiceProviderRole } from "@/lib/roles";

type AccountRole = { code: string; nom: string; niveau_couverture: string | null; actif: boolean };
// Catalogue public DB : seuls les postes autorisés et publiés sont proposés.

const compressPhoto = async (file: File): Promise<{ data: string; mime: string }> => {
  if (!file.type.startsWith("image/")) throw new Error("Sélectionnez une image.");
  if (file.size > 10 * 1024 * 1024) throw new Error("La photo originale ne doit pas dépasser 10 Mo.");

  const source = URL.createObjectURL(file);
  try {
    const image = await new Promise<HTMLImageElement>((resolve, reject) => {
      const img = new Image();
      img.onload = () => resolve(img);
      img.onerror = () => reject(new Error("Impossible de lire la photo."));
      img.src = source;
    });

    const maxW = 1200;
    const maxH = 1500;
    const scale = Math.min(1, maxW / image.naturalWidth, maxH / image.naturalHeight);
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
    canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
    const ctx = canvas.getContext("2d");
    if (!ctx) throw new Error("Préparation de la photo impossible.");
    ctx.drawImage(image, 0, 0, canvas.width, canvas.height);

    // Certains navigateurs ignorent image/webp et retournent du PNG.
    // On utilise donc le MIME réellement présent dans la data URL.
    const encode = (target: "image/webp" | "image/jpeg", q: number) => canvas.toDataURL(target, q);
    let data = encode("image/webp", 0.84);
    if (!data.startsWith("data:image/webp;base64,")) data = encode("image/jpeg", 0.84);
    if (data.length > 2_400_000) {
      const mime = data.startsWith("data:image/webp;base64,") ? "image/webp" : "image/jpeg";
      data = canvas.toDataURL(mime, 0.68);
    }
    if (data.length > 2_700_000) {
      const small = document.createElement("canvas");
      small.width = Math.min(900, canvas.width);
      small.height = Math.round((small.width / canvas.width) * canvas.height);
      small.getContext("2d")?.drawImage(canvas, 0, 0, small.width, small.height);
      const mime = data.startsWith("data:image/webp;base64,") ? "image/webp" : "image/jpeg";
      data = small.toDataURL(mime, 0.65);
    }
    const mime = data.match(/^data:(image\/[^;]+);base64,/)?.[1] || "image/jpeg";
    return { data, mime };
  } finally {
    URL.revokeObjectURL(source);
  }
};

const AccountRequest = ({ embedded = false, onClose }: { embedded?: boolean; onClose?: () => void }) => {
  const [roles, setRoles] = useState<AccountRole[]>([]);
  const [rolesLoading, setRolesLoading] = useState(true);
  const [formData, setFormData] = useState({
    nom: "", prenoms: "", genre: "", email: "", telephone: "", telephone_indicatif: "", telephone_local: "", poste: "",
    region: "", departement: "", district: "", sous_prefecture: "", message: "",
    username: "", password: "", passwordConfirmation: "", recruteur_user_id: "", type_piece_identite: "", numero_piece_identite: "", date_delivrance_piece: "", date_naissance: "", lieu_naissance: "",
  });
  const [photoPreview, setPhotoPreview] = useState("");
  const [photoPath, setPhotoPath] = useState("");
  const [photoFile, setPhotoFile] = useState<File | null>(null);
  const [photoUploading, setPhotoUploading] = useState(false);
  const [identityFrontPath, setIdentityFrontPath] = useState("");
  const [identityFrontFile, setIdentityFrontFile] = useState<File | null>(null);
  const [identityBackPath, setIdentityBackPath] = useState("");
  const [identityBackFile, setIdentityBackFile] = useState<File | null>(null);
  const [identityFrontPreview, setIdentityFrontPreview] = useState("");
  const [identityBackPreview, setIdentityBackPreview] = useState("");
  const [identityFrontUploading, setIdentityFrontUploading] = useState(false);
  const [identityBackUploading, setIdentityBackUploading] = useState(false);
  const [ocrLoading, setOcrLoading] = useState(false);
  const [ocrResult, setOcrResult] = useState<any>(null);
  const [ocrConfirmed, setOcrConfirmed] = useState(false);
  const [recruiters, setRecruiters] = useState<any[]>([]);
  const [recruitersLoading, setRecruitersLoading] = useState(false);
  const [errorDetail, setErrorDetail] = useState<any>(null);
  const photoInputRef = useRef<HTMLInputElement>(null);
  const identityFrontInputRef = useRef<HTMLInputElement>(null);
  const identityBackInputRef = useRef<HTMLInputElement>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [applicantSignature, setApplicantSignature] = useState<string | null>(null);
  const [contractAccepted, setContractAccepted] = useState(false);
  const [contractMode, setContractMode] = useState<"electronique" | "physique">("electronique");
  const [signedContractPath, setSignedContractPath] = useState("");
  const [signedContractFile, setSignedContractFile] = useState<File | null>(null);
  const [signedContractName, setSignedContractName] = useState("");
  const signedContractInputRef = useRef<HTMLInputElement>(null);
  const [successDialogOpen, setSuccessDialogOpen] = useState(false);
  const [contractViewerOpen, setContractViewerOpen] = useState(false);
  const { toast } = useToast();
  const navigate = useNavigate();

  useEffect(() => {
    let active = true;
    void (async () => {
      setRolesLoading(true);
      try {
        const { data, error } = await (supabase as any)
          .from("v_public_signup_roles")
          .select("code,nom,niveau_couverture,actif")
          .eq("actif", true)
          .order("niveau", { ascending: true })
          .order("nom", { ascending: true });
        if (error) throw error;
        if (active) setRoles((data || []).filter((role: AccountRole) =>
          ["commercial", "technicien", "mobilisateur_foncier"].includes(String(role.code).toLowerCase()) && Boolean(role.code && role.nom),
        ));
      } catch (error) {
        console.error("Impossible de charger les rôles actifs depuis la base", error);
        if (active) setRoles([]);
      } finally {
        if (active) setRolesLoading(false);
      }
    })();
    return () => { active = false; };
  }, []);

  useEffect(() => {
    let active = true;
    if (!formData.poste) {
      setRecruiters([]);
      setRecruitersLoading(false);
      return () => { active = false; };
    }
    setRecruitersLoading(true);
    void (async () => {
      try {
        const { data, error } = await (supabase as any).rpc("list_public_recruiters", {
          p_district_id: formData.district || null,
          p_region_id: formData.region || null,
          p_departement_id: formData.departement || null,
          p_sous_prefecture_id: formData.sous_prefecture || null,
        });
        if (error) throw error;
        if (active) setRecruiters(data || []);
      } catch (error) {
        console.error("Chargement des recruteurs habilités impossible", error);
        if (active) setRecruiters([]);
      } finally {
        if (active) setRecruitersLoading(false);
      }
    })();
    return () => { active = false; };
  }, [formData.poste, formData.district, formData.region, formData.departement, formData.sous_prefecture]);

  const deletePendingPhoto = async (pathToDelete: string) => {
    if (!pathToDelete) return;
    await supabase.functions.invoke("upload-account-request-photo", {
      body: { mode: "delete", path: pathToDelete },
    }).catch(() => undefined);
  };

  const handlePhoto = async (file?: File) => {
    if (!file) return;
    setPhotoUploading(true);
    try {
      if (photoPath) await deletePendingPhoto(photoPath);
      if (photoPreview) URL.revokeObjectURL(photoPreview);
      setPhotoPreview(URL.createObjectURL(file));
      setPhotoPath("");

      setPhotoFile(file);
      setPhotoPath("");
      
    } catch (error: any) {
      setPhotoPreview("");
      setPhotoPath("");
      toast({ variant: "destructive", title: "Photo non enregistrée", description: getSafeErrorMessage(error) });
    } finally {
      setPhotoUploading(false);
    }
  };

  const runIdentityOcr = async (imageDataUrl: string, side: "front" | "back") => {
    setOcrLoading(true);
    try {
      const data: any = await analyzeIdentityImage(imageDataUrl, formData.type_piece_identite || undefined);
      if (data?.success !== true) throw new Error(data?.error || "Analyse OCR indisponible");
      setOcrResult((previous: any) => ({ ...(previous || {}), ...(data || {}), faces_analysees: [...new Set([...(previous?.faces_analysees || []), side])] }));
      setFormData((prev) => ({
        ...prev,
        nom: data.nom || prev.nom,
        prenoms: data.prenoms || prev.prenoms,
        type_piece_identite: data.type_piece || prev.type_piece_identite,
        numero_piece_identite: data.numero_piece || prev.numero_piece_identite,
        date_delivrance_piece: data.date_delivrance || prev.date_delivrance_piece,
        date_naissance: data.date_naissance || prev.date_naissance,
        lieu_naissance: data.lieu_naissance || prev.lieu_naissance,
      }));
      setOcrConfirmed(false);

    } catch (error: any) {
      setOcrResult({ error: getSafeErrorMessage(error) });
      setOcrConfirmed(false);

    } finally {
      setOcrLoading(false);
    }
  };

  const handleIdentityPhoto = async (file: File | undefined, side: "front" | "back") => {
    if (!file) return;
    const setBusy = side === "front" ? setIdentityFrontUploading : setIdentityBackUploading;
    const setPath = side === "front" ? setIdentityFrontPath : setIdentityBackPath;
    const setPreview = side === "front" ? setIdentityFrontPreview : setIdentityBackPreview;
    const previousPath = side === "front" ? identityFrontPath : identityBackPath;
    setBusy(true);
    try {
      if (previousPath) await deletePendingPhoto(previousPath);
      const compressed = await compressPhoto(file);
      if (side === "front") setIdentityFrontFile(file); else setIdentityBackFile(file);
      setPath("");
      setPreview(URL.createObjectURL(file));
      await runIdentityOcr(compressed.data, side);

    } catch (error: any) {
      setPath("");
      setPreview("");
      toast({ variant: "destructive", title: "Pièce non enregistrée", description: getSafeErrorMessage(error) });
    } finally {
      setBusy(false);
    }
  };

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setErrorDetail(null);
    if (!["M", "F"].includes(formData.genre)) {
      toast({ variant: "destructive", title: "Genre requis", description: "Sélectionnez le genre avant d’envoyer votre demande." });
      return;
    }
    if (!formData.poste) {
      toast({ variant: "destructive", title: "Poste requis", description: "Sélectionnez le poste souhaité." });
      return;
    }

    if (!photoFile || !identityFrontFile || !identityBackFile || !formData.type_piece_identite || !ocrConfirmed) {
      toast({ variant: "destructive", title: "Dossier d'identité incomplet", description: "La photo de profil, le type de pièce, le recto, le verso et la confirmation des informations sont obligatoires." });
      return;
    }
    const requiresServiceContract = isServiceProviderRole(formData.poste);
    if (requiresServiceContract && contractMode === "electronique" && !contractAccepted) {
      toast({ variant: "destructive", title: "Contrat à accepter", description: "Cochez la case « J’ai lu et j’accepte le contrat de prestation » avant de signer." });
      return;
    }
    if (requiresServiceContract && contractMode === "electronique" && !applicantSignature) {
      toast({ variant: "destructive", title: "Signature obligatoire", description: "Signez le contrat de prestation dans la zone prévue avant d’envoyer votre demande." });
      return;
    }
    if (requiresServiceContract && contractMode === "physique" && !signedContractFile) { toast({ variant: "destructive", title: "Contrat signé requis", description: "Joignez le contrat signé avant de transmettre votre demande." }); return; }
    if (!formData.password || formData.password.length < 8 || formData.password.length > 64 || formData.password !== formData.passwordConfirmation) { toast({ variant: "destructive", title: "Mot de passe à vérifier", description: "Saisissez deux fois le même mot de passe (8 à 64 caractères)." }); return; }
    const selectedRole = roles.find((role) => role.code === formData.poste);
    const requiredCoverage = String(selectedRole?.niveau_couverture || "global").toLowerCase();
    const selectedDistrictLabel = Array.from(document.querySelectorAll("select")).flatMap((select) => Array.from(select.options)).find((option) => option.value === formData.district)?.textContent || "";
    const isDiasporaDistrict = selectedDistrictLabel.normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim().toLocaleLowerCase("fr-FR") === "diaspora";
    const missingGeography = requiredCoverage === "district" ? !formData.district
      : requiredCoverage === "region" ? (!formData.district || (!isDiasporaDistrict && !formData.region))
      : requiredCoverage === "departement" ? (!formData.district || (!isDiasporaDistrict && (!formData.region || !formData.departement)))
      : requiredCoverage === "sous_prefecture" ? (!formData.district || (!isDiasporaDistrict && (!formData.region || !formData.departement || !formData.sous_prefecture)))
      : false;
    if (missingGeography) {
      toast({ variant: "destructive", title: "Couverture géographique incomplète", description: isDiasporaDistrict
        ? "Le district Diaspora ne comporte pas de subdivisions régionales ou départementales. Ce poste exige un périmètre local : sélectionnez un autre district."
        : requiredCoverage === "departement" ? "Sélectionnez le district, la région et le département correspondant au poste."
        : requiredCoverage === "region" ? "Sélectionnez le district et la région correspondant au poste."
        : requiredCoverage === "sous_prefecture" ? "Sélectionnez le district, la région, le département et la sous-préfecture."
        : "Sélectionnez le district requis." });
      return;
    }
    if (!formData.recruteur_user_id) {
      toast({ variant: "destructive", title: "Collaborateur recruteur requis", description: recruitersLoading
        ? "La liste des collaborateurs habilités est encore en cours de chargement."
        : recruiters.length === 0 ? "Aucun collaborateur habilité ne couvre cette zone. Modifiez la zone ou contactez AgriCapital."
        : "Sélectionnez un collaborateur habilité pour la zone choisie." });
      return;
    }
    setIsSubmitting(true);
    const uploadedPendingPaths: string[] = [];
    let submissionStarted = false;
    let submissionErrorDetail: any = null;
    try {
      const [regionLookup, departmentLookup] = await Promise.all([
        formData.region ? (supabase as any).from("v_geo_regions").select("nom").eq("id", formData.region).maybeSingle() : Promise.resolve({ data: null, error: null }),
        formData.departement ? (supabase as any).from("v_geo_departements").select("nom").eq("id", formData.departement).maybeSingle() : Promise.resolve({ data: null, error: null }),
      ]);
      if (regionLookup.error || departmentLookup.error) throw regionLookup.error || departmentLookup.error;
      const regionName = regionLookup.data?.nom || "";
      const deptName = departmentLookup.data?.nom || "";
      const uploadData = async (data: string, mime: string, kind: string) => {
        const { data: uploaded, error: uploadError } = await supabase.functions.invoke("upload-account-request-photo", {
          body: { data, mime, kind },
        });
        if (uploadError || uploaded?.error || !uploaded?.path) throw new Error(uploaded?.error || uploadError?.message || "Enregistrement du fichier impossible.");
        const uploadedPath = String(uploaded.path);
        uploadedPendingPaths.push(uploadedPath);
        return uploadedPath;
      };
      const uploadPhoto = async (file: File, kind: string) => {
        const prepared = await compressPhoto(file);
        return uploadData(prepared.data, prepared.mime, kind);
      };
      const photoPathForSubmit = await uploadPhoto(photoFile!, "profile");
      const identityFrontPathForSubmit = await uploadPhoto(identityFrontFile!, "identity_front");
      const identityBackPathForSubmit = await uploadPhoto(identityBackFile!, "identity_back");
      let signedContractPathForSubmit: string | null = null;
      if (requiresServiceContract && contractMode === "physique" && signedContractFile) {
        const contractDataUrl = await new Promise<string>((resolve, reject) => {
          const reader = new FileReader();
          reader.onload = () => resolve(String(reader.result || ""));
          reader.onerror = () => reject(reader.error || new Error("Lecture du contrat impossible."));
          reader.readAsDataURL(signedContractFile);
        });
        signedContractPathForSubmit = await uploadData(contractDataUrl, signedContractFile.type, "signed_contract");
      }
      let applicantSignaturePath: string | null = null;
      if (requiresServiceContract && contractMode === "electronique" && applicantSignature) {
        const { data: signatureUpload, error: signatureError } = await supabase.functions.invoke("upload-account-request-photo", {
          body: { data: applicantSignature, mime: "image/png", kind: "signature" },
        });
        if (signatureError || signatureUpload?.error || !signatureUpload?.path) {
          throw new Error(signatureUpload?.error || signatureError?.message || "Enregistrement de la signature impossible.");
        }
        applicantSignaturePath = String(signatureUpload.path);
        uploadedPendingPaths.push(applicantSignaturePath);
      }
      submissionStarted = true;
      const { data, error } = await supabase.functions.invoke("submit-account-request", {
        body: {
          nom: formData.nom.trim(),
          prenoms: formData.prenoms.trim(),
          genre: formData.genre,
          nom_complet: [formData.nom, formData.prenoms].map((v) => String(v || "").trim()).filter(Boolean).join(" "),
          email: formData.email.trim(),
          telephone: formData.telephone.trim(),
          telephone_indicatif: formData.telephone_indicatif,
          telephone_local: formData.telephone_local,
          username: formData.username,
          password: formData.password,
          poste_souhaite: roles.find((role) => role.code === formData.poste)?.nom || formData.poste,
          role_souhaite: formData.poste,
          region_id: formData.region || null,
          departement_geo_id: formData.departement || null,
          sous_prefecture_id: formData.sous_prefecture || null,
          district_id: formData.district || null,
          departement: deptName || null,
          region: regionName || null,
          justification: formData.message || null,
          photo_url: photoPathForSubmit,
          signature_url: applicantSignaturePath,
          contract_mode: requiresServiceContract ? contractMode : null,
          signed_contract_url: signedContractPathForSubmit,
          type_piece_identite: formData.type_piece_identite,
          numero_piece_identite: formData.numero_piece_identite || null,
          date_delivrance_piece: formData.date_delivrance_piece || null,
          date_naissance: formData.date_naissance || null,
          lieu_naissance: formData.lieu_naissance || null,
          piece_identite_recto_url: identityFrontPathForSubmit,
          piece_identite_verso_url: identityBackPathForSubmit,
          ocr_identity_data: ocrResult || {},
          recruteur_user_id: formData.recruteur_user_id,
        },
      });
      const payload: any = data;
      if (error || payload?.error) {
        let functionMessage = error?.message;
        let contextPayload: any = null;
        if (error && typeof (error as any).context?.json === "function") {
          try {
            contextPayload = await (error as any).context.json();
            functionMessage = contextPayload?.message || contextPayload?.error || functionMessage;
          } catch { /* non JSON */ }
        }
        const detail = contextPayload || payload || {};
        submissionErrorDetail = {
          etape: detail?.step || "inconnue",
          raison: detail?.message || detail?.error || functionMessage || "Erreur inconnue",
          statut_http: (error as any)?.context?.status ?? null,
          horodatage: new Date().toISOString(),
        };
        setErrorDetail(submissionErrorDetail);
        throw new Error(payload?.message || payload?.error || functionMessage || "Envoi impossible");
      }

      setFormData((prev) => ({ ...prev, password: "", passwordConfirmation: "" }));
      setSuccessDialogOpen(true);
    } catch (error: any) {
      const failedStep = String(submissionErrorDetail?.etape || "");
      const persistedOrPossiblyPersisted = ["initialize_contract", "create_contract_record", "validate_saved_contract"].includes(failedStep);
      if (!submissionStarted || (failedStep && !persistedOrPossiblyPersisted)) {
        await Promise.all(uploadedPendingPaths.map((pathToDelete) => deletePendingPhoto(pathToDelete)));
      }
      const requestWasSaved = ["initialize_contract", "create_contract_record", "validate_saved_contract"].includes(failedStep);
      const clearMessage = submissionErrorDetail?.raison || getSafeErrorMessage(error) || "Un problème technique empêche l’envoi. Réessayez dans quelques instants.";
      toast({ variant: "destructive", title: requestWasSaved ? "Demande enregistrée" : "Demande non transmise", description: clearMessage });
    } finally {
      setIsSubmitting(false);
    }
  };

  const closeForm = () => { if (onClose) onClose(); else navigate("/login"); };

  return (
    <div className={embedded ? "w-full min-w-0 bg-background" : "min-h-screen flex items-center justify-center bg-gradient-to-br from-primary via-primary to-primary-hover p-3 sm:p-4"}>
      <Card className={embedded ? "my-0 w-full min-w-0 max-w-full rounded-none border-0 shadow-none sm:rounded-2xl" : "my-4 w-full max-w-[95%] min-w-0 shadow-strong sm:max-w-2xl"}>
        <CardHeader className="px-4 pb-3 text-center sm:px-6">
          <div className="flex justify-center mb-2 sm:mb-4">
            <img src="/images/Logo%20%20AgriCapital%20-360%C2%B0.png?v=20261023-official" alt="AgriCapital Logo" className="h-16 sm:h-24 w-auto max-w-full" />
          </div>
          <CardTitle className="text-xl sm:text-2xl">Demande de compte</CardTitle>
        </CardHeader>

        <CardContent className="min-w-0 px-4 pb-5 sm:px-6">
          <form onSubmit={handleSubmit} className="space-y-5">
            <div className="space-y-3"><h3 className="text-sm font-semibold">Étape 1 — Identité</h3><div className="rounded-xl border-2 border-primary/20 bg-primary/5 p-4">
              <input ref={photoInputRef} type="file" accept="image/*" className="sr-only" onChange={(e) => { void handlePhoto(e.target.files?.[0]); e.currentTarget.value = ""; }} />
              <button type="button" aria-label="Ajouter ou modifier la photo de profil" title="Photo de profil" onClick={() => photoInputRef.current?.click()} disabled={photoUploading} className="mx-auto flex h-28 w-28 items-center justify-center overflow-hidden rounded-full border-2 border-primary/25 bg-background shadow-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                {photoPreview ? <img src={photoPreview} alt="Photo de profil" className="h-full w-full object-cover" /> : photoUploading ? <Loader2 className="h-9 w-9 animate-spin text-primary" /> : <UserRound className="h-12 w-12 text-muted-foreground/70" />}
              </button>
            </div>

            <div className="rounded-xl border-2 border-primary/20 p-4 space-y-3">
              <div className="flex items-center gap-2"><FileText className="h-5 w-5 text-primary"/><Label className="text-sm font-semibold">Pièce d'identité *</Label></div>
              <Field label="Type de pièce *">
                <Select value={formData.type_piece_identite} onValueChange={(value) => { setFormData((prev) => ({ ...prev, type_piece_identite: value })); setOcrConfirmed(false); }}>
                  <SelectTrigger><SelectValue placeholder="Sélectionner le type de pièce"/></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="cni">Carte nationale d'identité</SelectItem>
                    <SelectItem value="passeport">Passeport</SelectItem>
                    <SelectItem value="attestation">Attestation d'identité</SelectItem>
                    <SelectItem value="carte_consulaire">Carte consulaire</SelectItem>
                    <SelectItem value="autre">Autre pièce officielle</SelectItem>
                  </SelectContent>
                </Select>
              </Field>
              <div className="grid grid-cols-2 gap-2">
                <div className="min-w-0 space-y-1">
                  <input ref={identityFrontInputRef} type="file" accept="image/*" className="sr-only" onChange={(e) => { void handleIdentityPhoto(e.target.files?.[0], "front"); e.currentTarget.value = ""; }}/>
                  <button type="button" aria-label="Ajouter ou modifier le recto" title="Recto" onClick={() => identityFrontInputRef.current?.click()} disabled={identityFrontUploading} className="flex aspect-[1.55] w-full items-center justify-center overflow-hidden rounded-lg border border-border bg-muted/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                    {identityFrontPreview ? <img src={identityFrontPreview} alt="Recto de la pièce" className="h-full w-full object-contain"/> : identityFrontUploading ? <Loader2 className="h-7 w-7 animate-spin text-primary"/> : <FileImage className="h-8 w-8 text-muted-foreground"/>}
                  </button>
                  <span className="block truncate text-center text-[11px] text-muted-foreground">Recto</span>
                </div>
                <div className="min-w-0 space-y-1">
                  <input ref={identityBackInputRef} type="file" accept="image/*" className="sr-only" onChange={(e) => { void handleIdentityPhoto(e.target.files?.[0], "back"); e.currentTarget.value = ""; }}/>
                  <button type="button" aria-label="Ajouter ou modifier le verso" title="Verso" onClick={() => identityBackInputRef.current?.click()} disabled={identityBackUploading} className="flex aspect-[1.55] w-full items-center justify-center overflow-hidden rounded-lg border border-border bg-muted/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                    {identityBackPreview ? <img src={identityBackPreview} alt="Verso de la pièce" className="h-full w-full object-contain"/> : identityBackUploading ? <Loader2 className="h-7 w-7 animate-spin text-primary"/> : <FileImage className="h-8 w-8 text-muted-foreground"/>}
                  </button>
                  <span className="block truncate text-center text-[11px] text-muted-foreground">Verso</span>
                </div>
              </div>
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <Field label="Numéro de pièce"><Input value={formData.numero_piece_identite} onChange={(e) => { setFormData((prev) => ({ ...prev, numero_piece_identite: e.target.value })); setOcrConfirmed(false); }}/></Field>
                <Field label="Date de délivrance"><Input type="date" value={formData.date_delivrance_piece} onChange={(e) => { setFormData((prev) => ({ ...prev, date_delivrance_piece: e.target.value })); setOcrConfirmed(false); }}/></Field>
                <Field label="Date de naissance"><Input type="date" value={formData.date_naissance} onChange={(e) => { setFormData((prev) => ({ ...prev, date_naissance: e.target.value })); setOcrConfirmed(false); }}/></Field>
                <Field label="Lieu de naissance"><Input value={formData.lieu_naissance} onChange={(e) => { setFormData((prev) => ({ ...prev, lieu_naissance: e.target.value })); setOcrConfirmed(false); }}/></Field>
              </div>

            </div></div>

            <div className="space-y-3"><h3 className="text-sm font-semibold">Informations personnelles</h3><div className="grid grid-cols-1 gap-3 sm:grid-cols-2 sm:gap-4">
              <Field label="Nom *" icon={<User />}><Input required value={formData.nom} onChange={(e) => { setFormData({ ...formData, nom: e.target.value.toLocaleUpperCase("fr-FR") }); setOcrConfirmed(false); }} placeholder="Nom" /></Field>
               <Field label="Prénom *" icon={<User />}><Input required value={formData.prenoms} onChange={(e) => { setFormData({ ...formData, prenoms: e.target.value.toLocaleUpperCase("fr-FR") }); setOcrConfirmed(false); }} placeholder="Prénom" /></Field>
              <label className="flex items-start gap-2 text-sm rounded-md border border-primary/20 bg-primary/5 p-3">
                <input type="checkbox" className="mt-1 shrink-0" checked={ocrConfirmed} onChange={(e) => setOcrConfirmed(e.target.checked)}/>
                <span>Je confirme l’exactitude des informations de mon identité (nom, prénom et pièce justificative).</span>
              </label>
              <Field label="Genre *" icon={<User />}><Select value={formData.genre} onValueChange={(value) => setFormData((prev) => ({ ...prev, genre: value }))}><SelectTrigger className="w-full min-w-0"><SelectValue placeholder="Sélectionner le genre" /></SelectTrigger><SelectContent><SelectItem value="F">Féminin (F)</SelectItem><SelectItem value="M">Masculin (M)</SelectItem></SelectContent></Select></Field>
              <Field label="Email *" icon={<Mail />}><Input required type="email" value={formData.email} onChange={(e) => setFormData({ ...formData, email: e.target.value })} placeholder="votre@email.com" /></Field>
              <Field label="Téléphone *" icon={<Phone />}><CountryPhoneInput label="" required countryCode={formData.telephone_indicatif||undefined} localValue={formData.telephone_local||formData.telephone||""} onChange={v=>setFormData(x=>({...x,telephone_indicatif:v.callingCode,telephone_local:v.localValue,telephone:v.internationalValue}))}/></Field>
              <Field label="Poste souhaité *" icon={<Briefcase />}><Select value={formData.poste} disabled={rolesLoading || roles.length === 0} onValueChange={(value) => setFormData((prev) => ({ ...prev, poste: value, district: "", region: "", departement: "", sous_prefecture: "", recruteur_user_id: "" }))}><SelectTrigger><SelectValue placeholder={rolesLoading ? "Chargement des postes…" : roles.length ? "Sélectionner un poste" : "Aucun poste publié pour le moment"} /></SelectTrigger><SelectContent>{roles.map((role) => <SelectItem key={role.code} value={role.code}>{role.nom}</SelectItem>)}</SelectContent></Select></Field>
            </div></div>

            <div className="space-y-3">
              <RoleGeographyFields required role={formData.poste || "commercial"} value={{ districtId: formData.district, regionId: formData.region, departementId: formData.departement, sousPrefectureId: formData.sous_prefecture }} className="grid grid-cols-1 gap-3 sm:grid-cols-2" onChange={(g) => setFormData((prev) => ({ ...prev, district: g.districtId || "", region: g.regionId || "", departement: g.departementId || "", sous_prefecture: g.sousPrefectureId || "", recruteur_user_id: "" }))} />
            </div>

            <div className="rounded-xl border p-4 space-y-2">
              <Label className="text-sm font-semibold">Collaborateur recruteur *</Label>
              <Select value={formData.recruteur_user_id} onValueChange={(value) => setFormData((prev) => ({ ...prev, recruteur_user_id: value }))} disabled={recruitersLoading || recruiters.length === 0}>
                <SelectTrigger><SelectValue placeholder="Sélectionner un collaborateur"/></SelectTrigger>
                <SelectContent>{recruiters.map((item) => <SelectItem key={item.user_id} value={item.user_id}>{item.nom_complet} · {item.poste || "Collaborateur"}</SelectItem>)}</SelectContent>
              </Select>
            </div>

            <div className="space-y-3 rounded-lg border border-primary/25 bg-primary/5 p-4">
              <Label className="text-sm font-semibold flex items-center gap-2"><AtSign className="h-4 w-4" /> Identifiant souhaité</Label>
              <Field label="Nom d'utilisateur *"><Input required autoComplete="username" value={formData.username} onChange={(e) => setFormData({ ...formData, username: e.target.value })} placeholder="ex. : kouassi.jean" /></Field>
              <Field label="Mot de passe *"><Input required type="password" autoComplete="new-password" minLength={8} maxLength={64} value={formData.password} onChange={(e) => setFormData((prev) => ({ ...prev, password: e.target.value }))} placeholder="8 à 64 caractères" /></Field>
              <Field label="Confirmer le mot de passe *"><Input required type="password" autoComplete="new-password" minLength={8} maxLength={64} value={formData.passwordConfirmation} onChange={(e) => setFormData((prev) => ({ ...prev, passwordConfirmation: e.target.value }))} placeholder="Saisir à nouveau le mot de passe" /></Field>
            </div>

            {isServiceProviderRole(formData.poste) && (
              <div className="space-y-3 rounded-xl border border-primary/20 p-3">
                <h3 className="whitespace-nowrap text-xs font-semibold sm:text-sm">Contrat de prestation — {SERVICE_PROVIDER_CONTRACTS[formData.poste].type === "prestataire_commercial" ? "commerciale" : SERVICE_PROVIDER_CONTRACTS[formData.poste].type === "prestataire_technicien" ? "technique" : "mobilisation foncière"} *</h3>
                <Button type="button" variant="outline" size="sm" className="w-full whitespace-nowrap" onClick={() => setContractViewerOpen(true)}><FileText className="h-4 w-4"/>Lire le contrat</Button>
                <Dialog open={contractViewerOpen} onOpenChange={setContractViewerOpen}>
                  <DialogContent className="flex h-[90dvh] max-h-[90dvh] w-[min(96vw,900px)] flex-col overflow-hidden p-3 sm:p-5">
                    <DialogHeader><DialogTitle>Contrat de prestation</DialogTitle><DialogDescription>Modèle officiel AgriCapital.</DialogDescription></DialogHeader>
                    <iframe title="Contrat de prestation AgriCapital" src={SERVICE_PROVIDER_CONTRACTS[formData.poste].model + "#toolbar=1&navpanes=0&view=FitH"} loading="eager" className="min-h-0 flex-1 w-full rounded-md border" />
                    <a href={SERVICE_PROVIDER_CONTRACTS[formData.poste].model} target="_blank" rel="noopener noreferrer" className="text-center text-sm font-medium text-primary underline">Ouvrir le contrat en plein écran</a>
                  </DialogContent>
                </Dialog>
                <Field label="Mode de signature *">
                  <Select value={contractMode} onValueChange={(value: "electronique" | "physique") => { setContractMode(value); setApplicantSignature(null); setSignedContractPath(""); setSignedContractName(""); setContractAccepted(false); }}>
                    <SelectTrigger><SelectValue/></SelectTrigger>
                    <SelectContent><SelectItem value="electronique">Signature électronique</SelectItem><SelectItem value="physique">Signature physique</SelectItem></SelectContent>
                  </Select>
                </Field>
                {contractMode === "electronique" ? (
                  <div className="space-y-2">
                    <label className="flex items-start gap-2 text-sm"><Checkbox checked={contractAccepted} onCheckedChange={(v) => setContractAccepted(v === true)} className="mt-0.5" disabled={isSubmitting}/><span>J’accepte le contrat.</span></label>
                    <SignaturePad onChange={setApplicantSignature} disabled={isSubmitting || !contractAccepted}/>
                  </div>
                ) : (
                  <div className="space-y-2">
                    <input ref={signedContractInputRef} type="file" accept="application/pdf,image/jpeg,image/png,image/webp" className="sr-only" onChange={async (e) => {
                      const file = e.currentTarget.files?.[0]; e.currentTarget.value = ""; if (!file) return;
                      if (file.size > 10 * 1024 * 1024) { toast({variant:"destructive",title:"Fichier trop volumineux",description:"10 Mo maximum."}); return; }
                      try {
                        setSignedContractFile(file);
                        setSignedContractPath("");
                        setSignedContractName(file.name);
                      } catch(error:any) { toast({variant:"destructive",title:"Contrat non déposé",description:getSafeErrorMessage(error)}); }
                    }}/>
                    <button type="button" aria-label="Joindre ou remplacer le contrat signé" title="Contrat signé" onClick={() => signedContractInputRef.current?.click()} className="flex h-16 w-full items-center justify-center rounded-lg border border-dashed bg-muted/20 hover:border-primary">
                      {signedContractFile ? <CheckCircle2 className="h-8 w-8 text-primary"/> : <FileText className="h-9 w-9 text-muted-foreground"/ >}
                    </button>
                  </div>
                )}
              </div>
            )}

            {errorDetail && (
              <div role="alert" className="rounded-lg border-2 border-destructive/40 bg-destructive/5 p-4 space-y-2">
                {["initialize_contract", "create_contract_record", "validate_saved_contract"].includes(String(errorDetail.etape))
                  ? <p className="text-sm font-semibold text-destructive">Votre demande est enregistrée, mais une étape contractuelle reste à traiter.</p>
                  : <p className="text-sm font-semibold text-destructive">Votre demande n’a pas été transmise.</p>}
                <p className="text-sm text-destructive break-words">{errorDetail.raison || "Une vérification a empêché l’enregistrement de votre dossier."}</p>
                {errorDetail.etape && <p className="text-xs text-muted-foreground">Étape concernée : {String(errorDetail.etape).replaceAll("_", " ")}.</p>}
                {["initialize_contract", "create_contract_record", "validate_saved_contract"].includes(String(errorDetail.etape))
                  ? <p className="text-xs text-muted-foreground">Ne renvoyez pas une seconde demande. Contactez AgriCapital avec le motif affiché. Aucun compte n’a été activé.</p>
                  : <p className="text-xs text-muted-foreground">Corrigez le point indiqué puis cliquez à nouveau sur « Envoyer ». Aucun compte n’a été activé.</p>}
              </div>
            )}

            <div className="space-y-1.5">
              <Label htmlFor="message" className="text-sm flex items-center gap-2"><FileText className="h-3.5 w-3.5" /> Message / Justification</Label>
              <Textarea id="message" rows={3} value={formData.message} onChange={(e) => setFormData({ ...formData, message: e.target.value })} placeholder="Expliquez pourquoi vous souhaitez rejoindre AgriCapital..." />
            </div>

            <div className="form-actions pt-2">
              <Button type="button" variant="outline" onClick={closeForm}>Annuler</Button>
              <Button type="submit" disabled={isSubmitting || photoUploading || identityFrontUploading || identityBackUploading}>{isSubmitting ? "Envoi…" : "Envoyer"}</Button>
            </div>
          </form>
        </CardContent>
      </Card>
      <Dialog open={successDialogOpen} onOpenChange={(open) => { if (!open) { setSuccessDialogOpen(false); closeForm(); } }}>
        <DialogContent className="w-[calc(100vw-2rem)] max-w-sm rounded-2xl p-5">
          <DialogHeader className="text-left">
            <div className="mb-2 flex h-11 w-11 items-center justify-center rounded-full bg-primary/10 text-primary"><CheckCircle2 className="h-6 w-6"/></div>
            <DialogTitle>Demande transmise</DialogTitle>
            <DialogDescription className="sr-only">Votre dossier est en cours d’examen. Vous recevrez une notification dès qu’une décision sera prise. Après validation, votre accès sera activé.</DialogDescription>
          </DialogHeader>
          <DialogFooter><Button className="w-full" onClick={() => { setSuccessDialogOpen(false); closeForm(); }}>Retour à la connexion</Button></DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
};

const Field = ({ label, icon, children }: { label: string; icon?: ReactNode; children: ReactNode }) => (
  <div className="min-w-0 space-y-1.5">
    <Label className="flex items-center gap-2 text-sm">{icon && <span className="shrink-0">{icon}</span>}{label}</Label>
    {children}
  </div>
);

export default AccountRequest;
