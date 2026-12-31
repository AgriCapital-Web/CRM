import { useEffect, useRef, useState } from "react";
import html2canvas from "html2canvas";
import { jsPDF } from "jspdf";
import { CarteRecto, CarteVerso, type CarteData } from "@/components/cartes/CartePersonnel";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { useToast } from "@/hooks/use-toast";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Button } from "@/components/ui/button";
import { Avatar, AvatarFallback, AvatarImage } from "@/components/ui/avatar";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { GenderAvatar } from "@/components/common/GenderAvatar";
import { Shield, KeyRound, Save, Upload, UserRound, Camera, IdCard, FileDown, FileText, Download, Printer, Loader2, Copy } from "lucide-react";
import { formatStructuredPersonName } from "@/lib/utils";
import { useSignedUrl } from "@/hooks/useSignedUrl";
import { uploadFile } from "@/utils/storage";
import FileUploadVisual from "@/components/ui/file-upload-visual";
import PieceTypeSelect from "@/components/common/PieceTypeSelect";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import PersonalBudget from "@/components/finance/PersonalBudget";
import ExpenseApprovals from "@/components/finance/ExpenseApprovals";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";

const FileField = ({ label, onPick, current, bucket }: { label: string; onPick: (f: File) => Promise<void> | void; current?: string | null; bucket: string }) => {
  const currentUrl = useSignedUrl(bucket, current || null);
  const accept = label.toLocaleLowerCase("fr-FR").includes("photo") ? "image/*" : "image/*,application/pdf";
  return (
    <FileUploadVisual
      label={label}
      field={label.toLocaleLowerCase("fr-FR").replace(/[^a-z0-9]+/g, "_")}
      accept={accept}
      existingPreview={currentUrl || ""}
      onFileChange={(_, file) => { if (file) void Promise.resolve(onPick(file)).catch(() => undefined); }}
      compact
    />
  );
};

const Profil = () => {
  const { user, refreshProfile } = useAuth();
  const { can } = usePermissions();
  const canSeeExpenseApprovals = can("finance.approve_expenses") || can("system.global_admin");
  const canShareClientRegistration = can("clients.create");
  const isAdmin = can("utilisateurs.update") || can("parametres.manage_users");
  const { toast } = useToast();
  const [profile, setProfile] = useState<any>({});
  const [saving, setSaving] = useState(false);
  const [uploading, setUploading] = useState<string | null>(null);
  const [newPassword, setNewPassword] = useState("");
  const [passwordSaving, setPasswordSaving] = useState(false);
  const [myCard, setMyCard] = useState<CarteData | null>(null);
  const [cardLoading, setCardLoading] = useState(true);
  const [cardExporting, setCardExporting] = useState(false);
  const [myContracts, setMyContracts] = useState<any[]>([]);
  const [contractsLoading, setContractsLoading] = useState(true);
  const [contractAction, setContractAction] = useState<string | null>(null);
  const cardFrontRef = useRef<HTMLDivElement>(null);
  const cardBackRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!user?.id) return;
    (async () => {
      const { data, error } = await (supabase as any).from("profiles").select("*").eq("user_id", user.id).maybeSingle();
      if (error) toast({ variant: "destructive", title: "Profil indisponible", description: error.message });
      if (data) {
        setProfile(data);
        const { data: card, error: cardError } = await (supabase as any)
          .from("cartes_personnel")
          .select("id,matricule,code_verification,type_contrat,poste,departement,role_code,photo_url,date_delivrance,date_expiration,statut,mission,zone_intervention,statut_agent")
          .eq("profile_id", data.id)
          .maybeSingle();
        if (cardError) {
          console.error("Chargement de la carte personnelle impossible", cardError);
          toast({ variant: "destructive", title: "Carte indisponible", description: "Votre badge n'a pas pu être chargé. Réessayez plus tard." });
        } else if (card) {
          setMyCard({
            ...card,
            nom_complet: data.nom_complet || formatStructuredPersonName(data.nom, data.prenoms),
            poste: card.poste || data.poste || null,
            role_label: data.relation_rh || data.poste || null,
            role_codes: Array.isArray(data.role_codes) ? data.role_codes : [],
            photo_url: card.photo_url || data.photo_url || null,
            photo_bucket: card.photo_url ? "cartes-personnel" : "photos-profils",
            email: data.email || user?.email || null,
            telephone: data.telephone || null,
          } as CarteData);
        }
      }
      setCardLoading(false);
    })();
  }, [user?.id]);

  useEffect(() => {
    if (!user?.id) { setMyContracts([]); setContractsLoading(false); return; }
    let active = true;
    setContractsLoading(true);
    void (async () => {
      try {
        const { data, error } = await (supabase as any).from("contract_records")
          .select("id,reference,contract_type,status,validated_document_path,approved_at,created_at")
          .eq("owner_auth_user_id", user.id)
          .order("created_at", { ascending: false });
        if (error) throw error;
        if (active) setMyContracts(data || []);
      } catch (error) {
        console.error("Chargement de Mon contrat impossible", error);
        if (active) setMyContracts([]);
      } finally {
        if (active) setContractsLoading(false);
      }
    })();
    return () => { active = false; };
  }, [user?.id]);

  const openMyContract = async (contract: any, download = false) => {
    const popup = window.open("about:blank", "_blank");
    if (!popup) {
      toast({ variant: "destructive", title: "Fenêtre bloquée", description: "Autorisez les fenêtres contextuelles pour consulter votre contrat." });
      return;
    }
    setContractAction(contract.id + (download ? ":download" : ":open"));
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", {
        body: { action: "signed_url", id: contract.id, field: "validated_document_path", download },
      });
      if (error) throw error;
      if (data?.error || !data?.url) throw new Error(data?.error || "Document contractuel indisponible.");
      popup.location.href = data.url;
    } catch (error: any) {
      popup.close();
      toast({ variant: "destructive", title: download ? "Téléchargement impossible" : "Ouverture impossible", description: error?.message || "Votre contrat n'a pas pu être ouvert." });
    } finally {
      setContractAction(null);
    }
  };

  const set = (k: string, v: any) => setProfile((p: any) => ({ ...p, [k]: v }));

  const exportStaffCard = async (mode: "download" | "print") => {
    if (!myCard || !cardFrontRef.current || !cardBackRef.current) return;
    const printWindow = mode === "print" ? window.open("about:blank", "_blank") : null;
    if (mode === "print" && !printWindow) {
      toast({ variant: "destructive", title: "Fenêtre bloquée", description: "Autorisez les fenêtres contextuelles pour ouvrir le document d'impression." });
      return;
    }
    setCardExporting(true);
    try {
      await (document as any).fonts?.ready;
      const renderSide = async (element: HTMLDivElement) => {
        const images = Array.from(element.querySelectorAll("img"));
        await Promise.all(images.map((img) => img.complete ? Promise.resolve() : new Promise<void>((resolve) => { img.onload = () => resolve(); img.onerror = () => resolve(); })));
        return html2canvas(element, { scale: 4, width: 540, height: 856, backgroundColor: "#FFFFFF", useCORS: true, logging: false });
      };
      const front = await renderSide(cardFrontRef.current);
      const back = await renderSide(cardBackRef.current);
      const pdf = new jsPDF({ orientation: "portrait", unit: "mm", format: [54, 85.6], compress: true });
      pdf.addImage(front.toDataURL("image/png"), "PNG", 0, 0, 54, 85.6);
      pdf.addPage([54, 85.6], "portrait");
      pdf.addImage(back.toDataURL("image/png"), "PNG", 0, 0, 54, 85.6);
      const filename = "badge-agricapital-" + (myCard.matricule || "personnel") + ".pdf";
      if (mode === "download") pdf.save(filename);
      else if (printWindow) {
        const url = URL.createObjectURL(pdf.output("blob"));
        printWindow.location.href = url;
        printWindow.onload = () => { try { printWindow.focus(); printWindow.print(); } catch { /* Le lecteur PDF conserve le bouton d'impression. */ } };
      }
      toast({ title: mode === "print" ? "Document d'impression prêt" : "Badge haute résolution téléchargé", description: "PDF recto-verso au format physique 54 × 85,6 mm." });
    } catch (error: any) {
      printWindow?.close();
      toast({ variant: "destructive", title: "Export impossible", description: error?.message || "Le badge n'a pas pu être préparé." });
    } finally { setCardExporting(false); }
  };

  const upload = async (field: string, bucket: string, file: File) => {
    if (!user?.id) return;
    setUploading(field);
    try {
      const storageFolder = bucket === "pieces-identite" ? `profiles/${user.id}` : user.id;
      const res = await uploadFile(bucket, file, storageFolder);
      if (!res?.path) throw new Error("Le stockage n'a pas confirmé l'enregistrement du fichier.");
      set(field, res.path);
      // Le fichier est relié au profil immédiatement : pas besoin de cliquer sur Enregistrer.
      const { data: saved, error: saveError } = await (supabase as any)
        .from("profiles")
        .update({ [field]: res.path, updated_at: new Date().toISOString() })
        .eq("user_id", user.id)
        .select("user_id")
        .maybeSingle();
      if (saveError) throw saveError;
      if (!saved?.user_id) throw new Error("Le fichier est envoyé mais n'a pas pu être relié à votre profil.");
      if (field === "photo_url") await refreshProfile();
      toast({ title: "Fichier enregistré dans votre profil" });
    } catch (error: any) {
      toast({ variant: "destructive", title: "Envoi impossible", description: error?.message || "Le fichier n'a pas pu être envoyé." });
      throw error;
    } finally {
      setUploading(null);
    }
  };

  const save = async () => {
    if (!user?.id) return;
    setSaving(true);
    try {
      const fields = [
        "nom_complet", "genre", "telephone", "telephone_indicatif", "telephone_local", "adresse_mail_secondaire", "telephone_secondaire", "telephone_secondaire_indicatif", "telephone_secondaire_local", "telephone_principal_whatsapp", "telephone_secondaire_whatsapp", "whatsapp", "whatsapp_indicatif", "whatsapp_local", "ville", "quartier",
        "type_piece_identite", "numero_piece_identite", "photo_url", "piece_identite_recto_url", "piece_identite_verso_url",
        "contact_urgence_nom", "contact_urgence_telephone1", "contact_urgence_telephone1_indicatif", "contact_urgence_telephone1_local", "contact_urgence_telephone2", "contact_urgence_telephone2_indicatif", "contact_urgence_telephone2_local", "contact_urgence_email", "contact_urgence_photo_url",
      ];
      const payload: any = {};
      fields.forEach((k) => (payload[k] = profile[k] ?? null));
      payload.nom_complet = [String(profile.nom || "").trim(), String(profile.prenoms || "").trim()].filter(Boolean).join(" ") || profile.nom_complet || null;
      payload.telephone_principal_whatsapp = !!profile.telephone_principal_whatsapp;
      payload.telephone_secondaire_whatsapp = !!profile.telephone_secondaire_whatsapp;
      payload.whatsapp = profile.telephone_principal_whatsapp ? (profile.telephone || null) : profile.telephone_secondaire_whatsapp ? (profile.telephone_secondaire || null) : null;
      payload.whatsapp_indicatif = null;
      payload.whatsapp_local = null;
      if (isAdmin) {
        payload.email = profile.email || null;
        payload.telephone = profile.telephone || null;
        payload.telephone_indicatif = profile.telephone_indicatif || null;
        payload.telephone_local = profile.telephone_local || null;
        payload.whatsapp = profile.telephone_principal_whatsapp ? profile.telephone : profile.telephone_secondaire_whatsapp ? (profile.telephone_secondaire || null) : null;
        payload.telephone_principal_whatsapp = !!profile.telephone_principal_whatsapp;
        payload.telephone_secondaire_whatsapp = !!profile.telephone_secondaire_whatsapp;
        payload.whatsapp_indicatif = null;
        payload.whatsapp_local = null;
        payload.username = profile.username || null;
        payload.poste = profile.poste || null;
      }
      const { data: savedProfile, error } = await (supabase as any)
        .from("profiles")
        .update({ ...payload, updated_at: new Date().toISOString() })
        .eq("user_id", user.id)
        .select("user_id")
        .maybeSingle();
      if (error) throw error;
      if (!savedProfile?.user_id) {
        throw new Error("Aucune modification n'a été confirmée par la base de données. Vérifiez vos droits d'accès puis réessayez.");
      }
      if (isAdmin && profile.email && profile.email !== user.email) {
        const { error: e } = await supabase.auth.updateUser({ email: profile.email });
        if (e) throw e;
      }
      await refreshProfile();
      toast({ title: "Profil mis à jour" });
    } catch (e: any) {
      toast({ variant: "destructive", title: "Modification impossible", description: e?.message || "Erreur inconnue" });
    } finally {
      setSaving(false);
    }
  };

  const changePassword = async () => {
    if (!newPassword) return;
    setPasswordSaving(true);
    try {
      const { error } = await supabase.auth.updateUser({ password: newPassword });
      if (error) throw error;
      setNewPassword("");
      toast({ title: "Mot de passe modifié" });
    } catch (e: any) {
      toast({ variant: "destructive", title: "Mot de passe impossible", description: e?.message || "Erreur" });
    } finally {
      setPasswordSaving(false);
    }
  };

  const photoBucket = String(profile.photo_url || "").startsWith("pending/") ? "account-request-photos" : "photos-profils";
  const photoUrl = useSignedUrl(photoBucket, profile.photo_url);
  const urgPhotoUrl = useSignedUrl("photos-profils", profile.contact_urgence_photo_url);
  const lockHint = isAdmin ? undefined : "Modifiable uniquement par l'administrateur";

  return (
    <ProtectedRoute>
      <MainLayout>
        <div className="mx-auto w-full max-w-5xl min-w-0 space-y-4 px-0 sm:space-y-5">
          <div>
            <h1 className="text-xl sm:text-2xl font-bold">Mon espace</h1>
            
          </div>
          <Tabs defaultValue="profil" className="space-y-4">
            <TabsList className={`grid h-auto min-h-10 w-full ${canSeeExpenseApprovals ? "grid-cols-4 sm:w-[680px]" : "grid-cols-3 sm:w-[520px]"} gap-1 p-1 sm:h-10`}>
              <TabsTrigger value="profil" className="min-w-0 whitespace-normal px-1 text-xs leading-tight sm:text-sm">Profil</TabsTrigger>
              <TabsTrigger value="depenses" className="min-w-0 whitespace-normal px-1 text-xs leading-tight sm:text-sm">Mon budget</TabsTrigger>
              {canSeeExpenseApprovals && <TabsTrigger value="validations" className="min-w-0 whitespace-normal px-1 text-xs leading-tight sm:text-sm">Dépenses à valider</TabsTrigger>}
              <TabsTrigger value="carte" className="min-w-0 whitespace-normal px-1 text-xs leading-tight sm:text-sm">Carte pro</TabsTrigger>
            </TabsList>
            <TabsContent value="profil" className="mt-0 space-y-4">
          <Card>
            <CardContent className="p-3 sm:p-4">
              <div className="flex flex-col sm:flex-row items-center gap-5">
                <div className="flex shrink-0 items-center gap-3">
                  <div className="relative shrink-0">
                    <button type="button" className="relative block rounded-full focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary" title="Ajouter ou modifier la photo de profil" aria-label="Ajouter ou modifier la photo de profil" onClick={() => document.getElementById("profile-photo-picker")?.click()}>
                      <GenderAvatar src={photoUrl} gender={profile.genre} alt="Photo de profil" className="h-24 w-24" />
                      <span className="absolute bottom-0 right-0 flex h-8 w-8 items-center justify-center rounded-full border border-emerald-700 bg-background text-emerald-800 shadow-sm"><Camera className="h-4 w-4" /></span>
                    </button>
                    <input id="profile-photo-picker" type="file" accept="image/*" capture="user" className="sr-only" onChange={(e) => { const file=e.currentTarget.files?.[0]; if(file) void upload("photo_url","photos-profils",file); e.currentTarget.value=""; }} />
                  </div>
                  {myContracts.some((contract) => contract.status === "approved" && contract.validated_document_path) && (
                    <Button type="button" size="sm" variant="outline" className="h-10 gap-2 px-3" title="Consulter mon contrat" aria-label="Consulter mon contrat" onClick={() => {
                      const contract = myContracts.find((item) => item.status === "approved" && item.validated_document_path);
                      if (contract) void openMyContract(contract, false);
                    }} disabled={Boolean(contractAction)}>
                      <FileText className="h-4 w-4" /><span className="hidden sm:inline">Mon contrat</span>
                    </Button>
                  )}
                </div>
                <div className="flex-1">
                  <h2 className="text-xl font-bold">{formatStructuredPersonName(profile.nom, profile.prenoms)}</h2>
                  <p className="text-sm text-muted-foreground">{profile.email || user?.email || "—"}</p>
                  {canShareClientRegistration && (() => {
                    const commercialNumber = String(profile.telephone || [profile.telephone_indicatif, profile.telephone_local].filter(Boolean).join("")).replace(/[^0-9]/g, "");
                    if (!/^\d{8,15}$/.test(commercialNumber)) return null;
                    const clientLink = "https://app.agricapital.ci/client/" + commercialNumber;
                    return <Button type="button" size="sm" variant="outline" className="mt-2" onClick={async () => {
                      try { await navigator.clipboard.writeText(clientLink); toast({ title: "Lien client copié", description: "Vous pouvez maintenant le partager avec vos clients." }); }
                      catch { toast({ variant: "destructive", title: "Copie impossible", description: clientLink }); }
                    }}><Copy className="mr-2 h-4 w-4"/>Copier mon lien client</Button>;
                  })()}
                </div>
                
              </div>
            </CardContent>
          </Card>



          {myContracts.length > 0 && (
            <Card>
              <CardHeader>
                <CardTitle className="flex items-center gap-2"><FileText className="h-5 w-5 text-primary" />Mon contrat</CardTitle>
              </CardHeader>
              <CardContent className="space-y-3">
                {contractsLoading ? <div className="flex items-center gap-2 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" />Chargement de votre contrat…</div>
                : myContracts.map((contract) => {
                  const ready = contract.status === "approved" && Boolean(contract.validated_document_path);
                  const busyOpen = contractAction === contract.id + ":open";
                  const busyDownload = contractAction === contract.id + ":download";
                  return <div key={contract.id} className="flex flex-col gap-3 rounded-lg border p-3 sm:flex-row sm:items-center sm:justify-between">
                    <div className="min-w-0">
                      <p className="font-medium">{contract.contract_type?.startsWith("prestataire_") ? "Contrat de prestation" : "Contrat AgriCapital"}</p>
                      <p className="text-xs text-muted-foreground">{contract.reference} · {new Date(contract.created_at).toLocaleDateString("fr-FR")}</p>
                      {!ready && <p className="mt-1 text-xs text-muted-foreground">Votre contrat est en cours de finalisation par la Direction.</p>}
                    </div>
                    {ready && <div className="flex flex-wrap gap-2">
                      <Button type="button" size="sm" variant="outline" onClick={() => void openMyContract(contract, false)} disabled={Boolean(contractAction)}>
                        {busyOpen ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <FileText className="mr-2 h-4 w-4" />}Mon contrat
                      </Button>
                      <Button type="button" size="sm" onClick={() => void openMyContract(contract, true)} disabled={Boolean(contractAction)}>
                        {busyDownload ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <Download className="mr-2 h-4 w-4" />}Télécharger
                      </Button>
                    </div>}
                  </div>;
                })}
              </CardContent>
            </Card>
          )}

          <Card>
            <CardHeader><CardTitle>Informations personnelles</CardTitle></CardHeader>
            <CardContent className="grid min-w-0 grid-cols-1 gap-x-5 gap-y-4 sm:grid-cols-2 sm:gap-y-5">
              <div><Label>Nom</Label><Input className="text-sm" value={profile.nom || String(profile.nom_complet || "").trim().split(/\\s+/)[0] || ""} onChange={(e) => set("nom", e.target.value)} /></div>
              <div><Label>Prénom(s)</Label><Input className="text-sm" value={profile.prenoms || String(profile.nom_complet || "").trim().split(/\\s+/).slice(1).join(" ") || ""} onChange={(e) => set("prenoms", e.target.value)} /></div>
              <div className="min-w-0 space-y-1.5"><Label>Genre</Label><Select value={profile.genre || ""} onValueChange={(value) => set("genre", value)}><SelectTrigger className="w-full min-w-0"><SelectValue placeholder="Sélectionner le genre" /></SelectTrigger><SelectContent><SelectItem value="F">Féminin (F)</SelectItem><SelectItem value="M">Masculin (M)</SelectItem></SelectContent></Select></div>
              <div><Label>Nom d'utilisateur</Label><Input className="text-sm" value={profile.username || ""} disabled={!isAdmin} title={lockHint} onChange={(e) => set("username", e.target.value)} /></div>
              <div><Label>Email principal (facultatif)</Label><Input className="text-sm" type="email" value={profile.email || user?.email || ""} disabled={!isAdmin} title={lockHint} onChange={(e) => set("email", e.target.value)} /></div>
              <div className="min-w-0 w-full space-y-2">
                <CountryPhoneInput label="Téléphone principal" compact countryCode={profile.telephone_indicatif || undefined} localValue={profile.telephone_local || profile.telephone || ""} onChange={(v) => { set("telephone_indicatif", v.callingCode); set("telephone_local", v.localValue); set("telephone", v.internationalValue); }} />
                <label className="flex items-center gap-2 text-xs"><Checkbox checked={!!profile.telephone_principal_whatsapp} onCheckedChange={(v) => set("telephone_principal_whatsapp",v===true)} />Dispose d'un compte WhatsApp !</label>
              </div>
              <div><Label>Email secondaire (facultatif)</Label><Input className="text-sm" type="email" value={profile.adresse_mail_secondaire || ""} onChange={(e) => set("adresse_mail_secondaire", e.target.value)} /></div>
              <div className="min-w-0 w-full space-y-2">
                <CountryPhoneInput
                  label="Téléphone secondaire"
                  compact
                  countryCode={profile.telephone_secondaire_indicatif || undefined}
                  localValue={profile.telephone_secondaire_local || profile.telephone_secondaire || ""}
                  onChange={(v) => { set("telephone_secondaire_indicatif", v.callingCode); set("telephone_secondaire_local", v.localValue); set("telephone_secondaire", v.internationalValue); }}
                />
                <label className="flex items-center gap-2 text-xs"><Checkbox checked={!!profile.telephone_secondaire_whatsapp} onCheckedChange={(v) => set("telephone_secondaire_whatsapp",v===true)} />Dispose d'un compte WhatsApp !</label>
              </div>
              <div className="col-span-1 grid min-w-0 grid-cols-1 sm:grid-cols-2 gap-2">
                <div className="min-w-0"><Label>Ville</Label><Input className="min-w-0 text-sm" value={profile.ville || ""} onChange={(e) => set("ville", e.target.value)} /></div>
                <div className="min-w-0"><Label>Quartier</Label><Input className="min-w-0 text-sm" value={profile.quartier || ""} onChange={(e) => set("quartier", e.target.value)} /></div>
              </div>
            </CardContent>
          </Card>

          <Card>
            <CardHeader><CardTitle className="flex items-center gap-2"><Shield className="h-5 w-5" />Documents personnels</CardTitle></CardHeader>
            <CardContent className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-3 sm:gap-4">
              <div className="col-span-1 grid min-w-0 grid-cols-[0.8fr_1.2fr] gap-2 sm:col-span-2">
                <div className="min-w-0 [&_button]:h-9 [&_button]:text-sm"><Label>Type de pièce</Label><PieceTypeSelect value={profile.type_piece_identite || ""} onChange={(v) => set("type_piece_identite", v)} /></div>
                <div className="min-w-0"><Label>Numéro de pièce</Label><Input className="min-w-0 text-sm" value={profile.numero_piece_identite || ""} onChange={(e) => set("numero_piece_identite", e.target.value)} /></div>
              </div>
              <div className="grid min-w-0 grid-cols-2 gap-2 sm:col-span-3 sm:gap-3">
                <div className="min-w-0 rounded-md border p-2"><FileField label="Recto" current={profile.piece_identite_recto_url} onPick={(f) => upload("piece_identite_recto_url", "pieces-identite", f)} bucket="pieces-identite" /></div>
                <div className="min-w-0 rounded-md border p-2"><FileField label="Verso" current={profile.piece_identite_verso_url} onPick={(f) => upload("piece_identite_verso_url", "pieces-identite", f)} bucket="pieces-identite" /></div>
              </div>
            </CardContent>
          </Card>

          <Card>
            <CardHeader><CardTitle className="flex items-center gap-2"><UserRound className="h-5 w-5" />Personne à contacter en cas d'urgence</CardTitle></CardHeader>
            <CardContent className="grid min-w-0 grid-cols-[64px_minmax(0,1fr)] gap-3 sm:grid-cols-3 sm:gap-4">
              <div className="col-span-1 flex min-w-0 items-center justify-center gap-3 sm:col-span-1">
                <div className="relative shrink-0">
                  <button type="button" className="block rounded-full focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary" title="Ajouter ou modifier la photo du contact d'urgence" aria-label="Ajouter ou modifier la photo du contact d'urgence" onClick={() => document.getElementById("emergency-photo-picker")?.click()}>
                    <Avatar className="h-16 w-16"><AvatarImage src={urgPhotoUrl || ""} /><AvatarFallback className="bg-muted"><Camera className="h-5 w-5 text-emerald-800" /></AvatarFallback></Avatar>
                  </button>
                  {!urgPhotoUrl && <span className="pointer-events-none absolute -bottom-1 -right-1 flex h-7 w-7 items-center justify-center rounded-full border border-emerald-700 bg-background text-emerald-800 shadow-sm"><Upload className="h-3.5 w-3.5" /></span>}
                  <input id="emergency-photo-picker" type="file" accept="image/*" capture="user" className="sr-only" onChange={(e) => { const file=e.currentTarget.files?.[0]; if(file) void upload("contact_urgence_photo_url","photos-profils",file); e.currentTarget.value=""; }} />
                </div>
              </div>
              <div className="col-span-1 min-w-0 w-full sm:col-span-1"><Label>Nom et prénom</Label><Input className="text-sm" value={profile.contact_urgence_nom || ""} onChange={(e) => set("contact_urgence_nom", e.target.value)} /></div>
              <div className="col-span-2 min-w-0 w-full sm:col-span-1">
              <CountryPhoneInput
                label="Téléphone 1"
                compact
                countryCode={profile.contact_urgence_telephone1_indicatif || undefined}
                localValue={profile.contact_urgence_telephone1_local || profile.contact_urgence_telephone1 || ""}
                onChange={(v) => { set("contact_urgence_telephone1_indicatif", v.callingCode); set("contact_urgence_telephone1_local", v.localValue); set("contact_urgence_telephone1", v.internationalValue); }}
              />
              </div>
              <div className="col-span-2 min-w-0 w-full sm:col-span-1">
              <CountryPhoneInput
                label="Téléphone 2"
                compact
                countryCode={profile.contact_urgence_telephone2_indicatif || undefined}
                localValue={profile.contact_urgence_telephone2_local || profile.contact_urgence_telephone2 || ""}
                onChange={(v) => { set("contact_urgence_telephone2_indicatif", v.callingCode); set("contact_urgence_telephone2_local", v.localValue); set("contact_urgence_telephone2", v.internationalValue); }}
              />
              </div>
              <div className="col-span-2 min-w-0 w-full sm:col-span-2"><Label>Email (facultatif)</Label><Input className="text-sm" type="email" value={profile.contact_urgence_email || ""} onChange={(e) => set("contact_urgence_email", e.target.value)} /></div>
            </CardContent>
          </Card>

          <div className="flex justify-stretch sm:justify-end">
            <Button className="w-full sm:w-auto" onClick={save} disabled={saving || !!uploading}><Save className="mr-2 h-4 w-4" />{saving ? "Enregistrement…" : "Enregistrer"}</Button>
          </div>

          <Card>
            <CardHeader><CardTitle className="flex items-center gap-2"><KeyRound className="h-5 w-5" />Sécurité</CardTitle></CardHeader>
            <CardContent className="space-y-3">
              <Label>Nouveau mot de passe</Label>
              <Input className="text-sm" type="password" value={newPassword} onChange={(e) => setNewPassword(e.target.value)} />
              <Button className="w-full" onClick={changePassword} disabled={passwordSaving || !newPassword}><KeyRound className="mr-2 h-4 w-4" />{passwordSaving ? "Modification…" : "Modifier le mot de passe"}</Button>
            </CardContent>
          </Card>
          </TabsContent>
            <TabsContent value="depenses" className="mt-0"><PersonalBudget mode="personal" /></TabsContent>
          {canSeeExpenseApprovals && <TabsContent value="validations" className="mt-0"><ExpenseApprovals mode="approvals" /></TabsContent>}
          <TabsContent value="carte" className="mt-0 space-y-4">          <Card>
            <CardHeader>
              <CardTitle className="flex items-center gap-2"><IdCard className="h-5 w-5 text-primary" />Ma carte professionnelle</CardTitle>
            </CardHeader>
            <CardContent className="space-y-4">
              {cardLoading ? <div className="flex items-center gap-2 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" />Chargement de votre carte…</div>
              : myCard ? <>
                <div className="grid gap-4 sm:grid-cols-2 sm:items-start">
                  <div className="min-w-0">
                    <p className="font-semibold">{myCard.nom_complet}</p>
                    <p className="text-sm text-muted-foreground">{myCard.poste || myCard.role_label || "Collaborateur AgriCapital"}</p>
                    <p className="mt-1 font-mono text-xs text-muted-foreground">Matricule : {myCard.matricule}</p>
                  </div>
                  <div className="grid min-w-0 grid-cols-1 gap-3 sm:col-span-2 sm:grid-cols-2">
                  <div className="mx-auto w-[280px] max-w-full overflow-hidden rounded-xl border bg-muted/20 p-1" style={{height: 445}}><div style={{width:540,height:856,transform:"scale(.51)",transformOrigin:"top left"}}><CarteRecto carte={myCard} /></div></div>
                  <div className="mx-auto w-[280px] max-w-full overflow-hidden rounded-xl border bg-muted/20 p-1" style={{height: 445}}><div style={{width:540,height:856,transform:"scale(.51)",transformOrigin:"top left"}}><CarteVerso carte={myCard} /></div></div>
                </div>
                </div>
                <div className="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
                  <Button onClick={() => void exportStaffCard("download")} disabled={cardExporting} className="w-full sm:w-auto">
                    {cardExporting ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <FileDown className="mr-2 h-4 w-4" />}
                    Télécharger le badge HD (PDF)
                  </Button>
                  <Button variant="outline" onClick={() => void exportStaffCard("print")} disabled={cardExporting} className="w-full sm:w-auto">
                    <Printer className="mr-2 h-4 w-4" />Imprimer en haute résolution
                  </Button>
                </div>
                <div aria-hidden="true" className="pointer-events-none fixed -left-[10000px] top-0" style={{width:540}}>
                  <CarteRecto ref={cardFrontRef} carte={myCard} />
                  <CarteVerso ref={cardBackRef} carte={myCard} />
                </div>
              </> : <div className="rounded-lg border border-dashed p-4 text-sm text-muted-foreground">Aucune carte professionnelle associée.</div>}
            </CardContent>
          </Card>
          </TabsContent>
          </Tabs>


        </div>
      </MainLayout>
    </ProtectedRoute>
  );
};

export default Profil;
