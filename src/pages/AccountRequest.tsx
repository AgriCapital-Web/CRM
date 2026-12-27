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

import { User, Mail, Phone, Briefcase, MapPin, FileText, AtSign, Camera, Loader2, CheckCircle2 } from "lucide-react";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import { getSafeErrorMessage } from "@/lib/safeError";
import RoleGeographyFields from "@/components/common/RoleGeographyFields";
import SignaturePad from "@/components/common/SignaturePad";
import { Checkbox } from "@/components/ui/checkbox";
import { SERVICE_PROVIDER_CONTRACTS, isServiceProviderRole } from "@/lib/roles";
import { GenderAvatar } from "@/components/common/GenderAvatar";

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

const AccountRequest = () => {
  const [roles, setRoles] = useState<AccountRole[]>([]);
  const [rolesLoading, setRolesLoading] = useState(true);
  const [formData, setFormData] = useState({
    nom: "", prenoms: "", genre: "", email: "", telephone: "", telephone_indicatif: "", telephone_local: "", poste: "",
    region: "", departement: "", district: "", sous_prefecture: "", message: "",
    username: "", password: "", passwordConfirmation: "", recruteur_user_id: "", type_piece_identite: "", numero_piece_identite: "", date_delivrance_piece: "", date_naissance: "", lieu_naissance: "",
  });
  const [photoPreview, setPhotoPreview] = useState("");
  const [photoPath, setPhotoPath] = useState("");
  const [photoUploading, setPhotoUploading] = useState(false);
  const [identityFrontPath, setIdentityFrontPath] = useState("");
  const [identityBackPath, setIdentityBackPath] = useState("");
  const [identityFrontPreview, setIdentityFrontPreview] = useState("");
  const [identityBackPreview, setIdentityBackPreview] = useState("");
  const [identityFrontDataUrl, setIdentityFrontDataUrl] = useState("");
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
        if (active) setRoles((data || []).filter((role: AccountRole) => Boolean(role.code && role.nom)));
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
    if (formData.password.length < 8 || formData.password.length > 64) {
      toast({ variant: "destructive", title: "Mot de passe invalide", description: "Choisissez un mot de passe de 8 à 64 caractères." });
      return;
    }
    if (formData.password !== formData.passwordConfirmation) {
      toast({ variant: "destructive", title: "Confirmation incorrecte", description: "Les deux mots de passe ne correspondent pas." });
      return;
    }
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

      const compressed = await compressPhoto(file);
      const { data, error } = await supabase.functions.invoke("upload-account-request-photo", {
        body: compressed,
      });
      if (error || data?.error) throw new Error(data?.error || error?.message || "Upload impossible");
      setPhotoPath(String(data.path));
      toast({ title: "Photo prête", description: "La photo a été enregistrée avant la validation du formulaire." });
    } catch (error: any) {
      setPhotoPreview("");
      setPhotoPath("");
      toast({ variant: "destructive", title: "Photo non enregistrée", description: getSafeErrorMessage(error) });
    } finally {
      setPhotoUploading(false);
    }
  };

  const runIdentityOcr = async (imageDataUrl: string) => {
    setOcrLoading(true);
    try {
      const { data, error } = await supabase.functions.invoke("analyze-id-document", {
        body: { imageDataUrl, documentType: formData.type_piece_identite || undefined },
      });
      if (error || data?.error || data?.success !== true) throw new Error(data?.error || error?.message || "Analyse OCR indisponible");
      setOcrResult(data);
      setFormData((prev) => ({
        ...prev,
        nom: data.nom || prev.nom,
        prenoms: data.prenoms || prev.prenoms,
        type_piece_identite: data.type_piece || prev.type_piece_identite,
        numero_piece_identite: data.numero_piece || prev.numero_piece_identite,
        date_naissance: data.date_naissance || prev.date_naissance,
        lieu_naissance: data.lieu_naissance || prev.lieu_naissance,
      }));
      setOcrConfirmed(false);
      toast({ title: "Lecture de la pièce terminée", description: "Vérifiez et corrigez chaque information avant de confirmer." });
    } catch (error: any) {
      setOcrResult({ error: getSafeErrorMessage(error) });
      setOcrConfirmed(false);
      toast({ variant: "destructive", title: "OCR indisponible", description: "Vous pouvez renseigner les champs manuellement puis confirmer." });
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
      const kind = side === "front" ? "identity_front" : "identity_back";
      const { data, error } = await supabase.functions.invoke("upload-account-request-photo", { body: { ...compressed, kind } });
      if (error || data?.error || !data?.path) throw new Error(data?.error || error?.message || "Dépôt impossible");
      setPath(String(data.path));
      setPreview(URL.createObjectURL(file));
      if (side === "front") {
        setIdentityFrontDataUrl(compressed.data);
        await runIdentityOcr(compressed.data);
      }
      toast({ title: side === "front" ? "Recto enregistré" : "Verso enregistré", description: "La pièce a été déposée dans l'espace privé de la demande." });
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

    if (!photoPath || !identityFrontPath || !identityBackPath || !formData.type_piece_identite || !ocrConfirmed) {
      toast({ variant: "destructive", title: "Dossier d'identité incomplet", description: "La photo de profil, le type de pièce, le recto, le verso et la confirmation des informations sont obligatoires." });
      return;
    }
    const requiresServiceContract = isServiceProviderRole(formData.poste);
    if (requiresServiceContract && !contractAccepted) {
      toast({ variant: "destructive", title: "Contrat à accepter", description: "Cochez la case « J’ai lu et j’accepte le contrat de prestation » avant de signer." });
      return;
    }
    if (requiresServiceContract && !applicantSignature) {
      toast({ variant: "destructive", title: "Signature obligatoire", description: "Signez le contrat de prestation dans la zone prévue avant d’envoyer votre demande." });
      return;
    }
    if (!formData.recruteur_user_id) {
      toast({ variant: "destructive", title: "Recruteur requis", description: "Sélectionnez un collaborateur habilité pour la zone de votre demande." });
      return;
    }
    setIsSubmitting(true);
    try {
      const [regionLookup, departmentLookup] = await Promise.all([
        formData.region ? (supabase as any).from("v_geo_regions").select("nom").eq("id", formData.region).maybeSingle() : Promise.resolve({ data: null, error: null }),
        formData.departement ? (supabase as any).from("v_geo_departements").select("nom").eq("id", formData.departement).maybeSingle() : Promise.resolve({ data: null, error: null }),
      ]);
      if (regionLookup.error || departmentLookup.error) throw regionLookup.error || departmentLookup.error;
      const regionName = regionLookup.data?.nom || "";
      const deptName = departmentLookup.data?.nom || "";
      let applicantSignaturePath: string | null = null;
      if (requiresServiceContract && applicantSignature) {
        const { data: signatureUpload, error: signatureError } = await supabase.functions.invoke("upload-account-request-photo", {
          body: { data: applicantSignature, mime: "image/png", kind: "signature" },
        });
        if (signatureError || signatureUpload?.error || !signatureUpload?.path) {
          throw new Error(signatureUpload?.error || signatureError?.message || "Enregistrement de la signature impossible.");
        }
        applicantSignaturePath = String(signatureUpload.path);
      }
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
          photo_url: photoPath,
          signature_url: applicantSignaturePath,
          type_piece_identite: formData.type_piece_identite,
          numero_piece_identite: formData.numero_piece_identite || null,
          date_delivrance_piece: formData.date_delivrance_piece || null,
          date_naissance: formData.date_naissance || null,
          lieu_naissance: formData.lieu_naissance || null,
          piece_identite_recto_url: identityFrontPath,
          piece_identite_verso_url: identityBackPath,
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
        setErrorDetail({
          etape: detail?.step || "inconnue",
          raison: detail?.message || detail?.error || functionMessage || "Erreur inconnue",
          statut_http: (error as any)?.context?.status ?? null,
          horodatage: new Date().toISOString(),
        });
        throw new Error(payload?.message || payload?.error || functionMessage || "Envoi impossible");
      }

      setFormData((prev) => ({ ...prev, password: "", passwordConfirmation: "" }));
      toast({
        title: "Demande envoyée",
        description: "Votre demande a été enregistrée. Elle sera examinée par AgriCapital. Aucun accès n’est créé avant sa validation.",
      });
      navigate("/login");
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) || "Impossible d'envoyer la demande" });
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="min-h-screen flex items-center justify-center bg-gradient-to-br from-primary via-primary to-primary-hover p-3 sm:p-4">
      <Card className="w-full max-w-[95%] sm:max-w-2xl shadow-strong my-4 min-w-0">
        <CardHeader className="text-center px-4 sm:px-6 pb-4">
          <div className="flex justify-center mb-2 sm:mb-4">
            <img src="/images/Logo%20%20AgriCapital%20-360%C2%B0.png?v=20261023-official" alt="AgriCapital Logo" className="h-16 sm:h-24 w-auto max-w-full" />
          </div>
          <CardTitle className="text-xl sm:text-2xl">Demande de Création de Compte</CardTitle>
        </CardHeader>

        <CardContent className="px-4 sm:px-6">
          <form onSubmit={handleSubmit} className="space-y-5">
            <div className="space-y-3"><h3 className="text-sm font-semibold">Étape 1 — Identité</h3><div className="rounded-xl border-2 border-primary/20 bg-primary/5 p-4">
              <div className="flex flex-wrap items-center gap-2">
                <Camera className="h-5 w-5 text-primary" />
                <div className="min-w-0">
                  <Label className="text-sm font-semibold">Photo de profil *</Label>
                </div>
              </div>
              <div className="mt-4 grid grid-cols-1 gap-4 sm:grid-cols-[150px_1fr] sm:items-center">
                <div className="mx-auto flex h-28 w-28 items-center justify-center overflow-hidden rounded-xl border bg-background sm:mx-0">
                  {photoPreview ? <img src={photoPreview} alt="Aperçu de la photo" className="h-full w-full object-cover" /> : <GenderAvatar gender={formData.genre} className="h-full w-full" />}
                </div>
                <div className="min-w-0 space-y-3">
                  <input ref={photoInputRef} type="file" accept="image/*" className="sr-only" onChange={(e) => { void handlePhoto(e.target.files?.[0]); e.currentTarget.value = ""; }} />
                  <Button type="button" onClick={() => photoInputRef.current?.click()} disabled={photoUploading} className="min-h-11">
                    <Camera className="mr-2 h-4 w-4" />Prendre une photo ou importer une image
                  </Button>
                  <div className="flex flex-wrap items-center gap-2 text-xs">
                    {photoUploading ? <span className="inline-flex items-center gap-1 text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" />Enregistrement...</span> : photoPath ? <span className="inline-flex items-center gap-1 text-primary"><CheckCircle2 className="h-4 w-4" />Photo enregistrée</span> : <span className="text-muted-foreground">Obligatoire · JPG, PNG ou WebP · 10 Mo maximum avant compression</span>}
                  </div>
                </div>
              </div>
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
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <div className="space-y-2">
                  <Label className="text-xs">Recto *</Label>
                  <input ref={identityFrontInputRef} type="file" accept="image/*" className="sr-only" onChange={(e) => { void handleIdentityPhoto(e.target.files?.[0], "front"); e.currentTarget.value = ""; }}/>
                  <Button type="button" variant="outline" className="w-full" onClick={() => identityFrontInputRef.current?.click()} disabled={identityFrontUploading}><Camera className="mr-2 h-4 w-4"/>{identityFrontUploading ? "Enregistrement…" : "Importer le recto"}</Button>
                  {identityFrontPreview && <img src={identityFrontPreview} alt="Aperçu du recto" className="h-36 w-full rounded-md border object-contain bg-background"/>}
                  {identityFrontPath && <span className="text-xs text-primary">Recto enregistré</span>}
                </div>
                <div className="space-y-2">
                  <Label className="text-xs">Verso *</Label>
                  <input ref={identityBackInputRef} type="file" accept="image/*" className="sr-only" onChange={(e) => { void handleIdentityPhoto(e.target.files?.[0], "back"); e.currentTarget.value = ""; }}/>
                  <Button type="button" variant="outline" className="w-full" onClick={() => identityBackInputRef.current?.click()} disabled={identityBackUploading}><Camera className="mr-2 h-4 w-4"/>{identityBackUploading ? "Enregistrement…" : "Importer le verso"}</Button>
                  {identityBackPreview && <img src={identityBackPreview} alt="Aperçu du verso" className="h-36 w-full rounded-md border object-contain bg-background"/>}
                  {identityBackPath && <span className="text-xs text-primary">Verso enregistré</span>}
                </div>
              </div>
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-md bg-muted/40 p-3">
                <p className="text-xs text-muted-foreground">{ocrLoading ? "Lecture automatique de la pièce…" : ocrResult?.error ? "Lecture automatique indisponible : saisie manuelle possible." : ocrResult ? `Lecture terminée · confiance ${Math.round(Number(ocrResult.confiance || 0) * 100)} %` : "Le recto sera analysé pour préremplir les champs."}</p>
                <Button type="button" variant="outline" size="sm" onClick={() => identityFrontDataUrl && void runIdentityOcr(identityFrontDataUrl)} disabled={!identityFrontDataUrl || ocrLoading}>{ocrLoading ? <Loader2 className="mr-2 h-4 w-4 animate-spin"/> : null}Relancer l'OCR</Button>
              </div>
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <Field label="Numéro de pièce"><Input value={formData.numero_piece_identite} onChange={(e) => { setFormData((prev) => ({ ...prev, numero_piece_identite: e.target.value })); setOcrConfirmed(false); }}/></Field>
                <Field label="Date de délivrance"><Input type="date" value={formData.date_delivrance_piece} onChange={(e) => { setFormData((prev) => ({ ...prev, date_delivrance_piece: e.target.value })); setOcrConfirmed(false); }}/></Field>
                <Field label="Date de naissance"><Input type="date" value={formData.date_naissance} onChange={(e) => { setFormData((prev) => ({ ...prev, date_naissance: e.target.value })); setOcrConfirmed(false); }}/></Field>
                <Field label="Lieu de naissance"><Input value={formData.lieu_naissance} onChange={(e) => { setFormData((prev) => ({ ...prev, lieu_naissance: e.target.value })); setOcrConfirmed(false); }}/></Field>
              </div>
              <label className="flex items-start gap-2 text-sm"><input type="checkbox" className="mt-1" checked={ocrConfirmed} onChange={(e) => setOcrConfirmed(e.target.checked)}/><span>J'ai vérifié et corrigé les informations extraites de ma pièce d'identité. Elles correspondent à mon document.</span></label>
            </div></div>

            <div className="space-y-3"><h3 className="text-sm font-semibold">Informations personnelles</h3><div className="grid grid-cols-1 gap-3 sm:grid-cols-2 sm:gap-4">
              <Field label="Nom *" icon={<User />}><Input required value={formData.nom} onChange={(e) => { setFormData({ ...formData, nom: e.target.value.toLocaleUpperCase("fr-FR") }); setOcrConfirmed(false); }} placeholder="Nom" /></Field>
               <Field label="Prénom *" icon={<User />}><Input required value={formData.prenoms} onChange={(e) => { setFormData({ ...formData, prenoms: e.target.value.toLocaleUpperCase("fr-FR") }); setOcrConfirmed(false); }} placeholder="Prénom" /></Field>
              <Field label="Genre *" icon={<User />}><Select value={formData.genre} onValueChange={(value) => setFormData((prev) => ({ ...prev, genre: value }))}><SelectTrigger className="w-full min-w-0"><SelectValue placeholder="Sélectionner le genre" /></SelectTrigger><SelectContent><SelectItem value="F">Féminin (F)</SelectItem><SelectItem value="M">Masculin (M)</SelectItem></SelectContent></Select></Field>
              <Field label="Email *" icon={<Mail />}><Input required type="email" value={formData.email} onChange={(e) => setFormData({ ...formData, email: e.target.value })} placeholder="votre@email.com" /></Field>
              <Field label="Téléphone *" icon={<Phone />}><CountryPhoneInput label="" required countryCode={formData.telephone_indicatif||undefined} localValue={formData.telephone_local||formData.telephone||""} onChange={v=>setFormData(x=>({...x,telephone_indicatif:v.callingCode,telephone_local:v.localValue,telephone:v.internationalValue}))}/></Field>
              <Field label="Poste souhaité *" icon={<Briefcase />}><Select value={formData.poste} disabled={rolesLoading || roles.length === 0} onValueChange={(value) => setFormData((prev) => ({ ...prev, poste: value, district: "", region: "", departement: "", sous_prefecture: "", recruteur_user_id: "" }))}><SelectTrigger><SelectValue placeholder={rolesLoading ? "Chargement des postes…" : roles.length ? "Sélectionner un poste" : "Aucun poste publié pour le moment"} /></SelectTrigger><SelectContent>{roles.map((role) => <SelectItem key={role.code} value={role.code}>{role.nom}</SelectItem>)}</SelectContent></Select></Field>
            </div></div>

            <div className="space-y-3">
              <Label className="text-sm font-medium flex items-center gap-2"><MapPin className="h-4 w-4" /> Couverture géographique</Label>
              <RoleGeographyFields required role={formData.poste} value={{ districtId: formData.district, regionId: formData.region, departementId: formData.departement, sousPrefectureId: formData.sous_prefecture }} className="grid grid-cols-1 gap-3 sm:grid-cols-2" onChange={(g) => setFormData((prev) => ({ ...prev, district: g.districtId || "", region: g.regionId || "", departement: g.departementId || "", sous_prefecture: g.sousPrefectureId || "", recruteur_user_id: "" }))} />
            </div>

            <div className="rounded-xl border p-4 space-y-2">
              <Label className="text-sm font-semibold">Collaborateur recruteur *</Label>
              <Select value={formData.recruteur_user_id} onValueChange={(value) => setFormData((prev) => ({ ...prev, recruteur_user_id: value }))} disabled={recruitersLoading || recruiters.length === 0}>
                <SelectTrigger><SelectValue placeholder={recruitersLoading ? "Recherche des collaborateurs habilités…" : recruiters.length ? "Sélectionner le recruteur" : "Aucun recruteur habilité pour cette zone"}/></SelectTrigger>
                <SelectContent>{recruiters.map((item) => <SelectItem key={item.user_id} value={item.user_id}>{item.nom_complet} · {item.poste || "Collaborateur"}</SelectItem>)}</SelectContent>
              </Select>
              <p className="text-xs text-muted-foreground">{recruitersLoading ? "Vérification des permissions et de la couverture géographique…" : recruiters.length ? "Seuls les collaborateurs actifs disposant du droit de création de comptes et couvrant la zone sélectionnée sont proposés." : "Modifiez la zone ou contactez AgriCapital : aucun collaborateur habilité n'est disponible pour cette couverture."}</p>
            </div>

            <div className="space-y-3 rounded-lg border border-primary/25 bg-primary/5 p-4">
              <Label className="text-sm font-semibold flex items-center gap-2"><AtSign className="h-4 w-4" /> Identifiant souhaité</Label>
              <Field label="Nom d'utilisateur *"><Input required autoComplete="username" value={formData.username} onChange={(e) => setFormData({ ...formData, username: e.target.value })} placeholder="ex. : kouassi.jean" /></Field>
              <Field label="Mot de passe *"><Input required type="password" autoComplete="new-password" minLength={8} maxLength={64} value={formData.password} onChange={(e) => setFormData((prev) => ({ ...prev, password: e.target.value }))} placeholder="8 à 64 caractères" /></Field>
              <Field label="Confirmer le mot de passe *"><Input required type="password" autoComplete="new-password" minLength={8} maxLength={64} value={formData.passwordConfirmation} onChange={(e) => setFormData((prev) => ({ ...prev, passwordConfirmation: e.target.value }))} placeholder="Saisir à nouveau le mot de passe" /></Field>
              <p className="text-xs text-muted-foreground">Votre mot de passe est chiffré pendant l’examen de la demande. Votre accès ne sera créé qu’après validation.</p>
            </div>

            {isServiceProviderRole(formData.poste) && (
              <div className="space-y-3 rounded-xl border-2 border-primary/25 p-4">
                <h3 className="text-sm font-semibold">Contrat de prestation — {SERVICE_PROVIDER_CONTRACTS[formData.poste].label} *</h3>
                <Button type="button" variant="outline" size="sm" asChild><a href={SERVICE_PROVIDER_CONTRACTS[formData.poste].model} target="_blank" rel="noopener noreferrer"><FileText className="mr-2 h-4 w-4" />Lire le contrat</a></Button>
                <label className="flex items-start gap-2 text-sm"><Checkbox checked={contractAccepted} onCheckedChange={(v) => setContractAccepted(v === true)} className="mt-0.5" disabled={isSubmitting} /><span>J’ai lu et j’accepte le contrat de prestation.</span></label>
                <SignaturePad onChange={setApplicantSignature} disabled={isSubmitting || !contractAccepted}/>
              </div>
            )}

            {errorDetail && (
              <div className="rounded-lg border-2 border-destructive/40 bg-destructive/5 p-4 space-y-2">
                <p className="text-sm font-semibold text-destructive">Votre demande n’a pas pu être envoyée.</p>
                
                <p className="text-sm text-muted-foreground">Étape : {errorDetail.etape || "non précisée"} · HTTP {errorDetail.statut_http || "—"}</p><p className="text-sm text-destructive break-words">{errorDetail.raison || "Vérifiez les informations saisies et réessayez."}</p>
                
                
              </div>
            )}

            <div className="space-y-1.5">
              <Label htmlFor="message" className="text-sm flex items-center gap-2"><FileText className="h-3.5 w-3.5" /> Message / Justification</Label>
              <Textarea id="message" rows={3} value={formData.message} onChange={(e) => setFormData({ ...formData, message: e.target.value })} placeholder="Expliquez pourquoi vous souhaitez rejoindre AgriCapital..." />
            </div>

            <div className="flex flex-col gap-3 pt-2 sm:flex-row">
              <Button type="button" variant="outline" onClick={() => navigate("/login")} className="w-full sm:flex-1">Annuler</Button>
              <Button type="submit" disabled={isSubmitting || photoUploading} className="w-full sm:flex-1">{isSubmitting ? "Envoi en cours..." : photoUploading ? "Photo en cours..." : "Envoyer la demande"}</Button>
            </div>
          </form>
        </CardContent>
      </Card>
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
