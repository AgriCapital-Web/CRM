import { useEffect, useMemo, useState } from "react";
import { Button } from "@/components/ui/button";
import { useToast } from "@/hooks/use-toast";
import { Download, FileText } from "lucide-react";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { buildContractFormSnapshot } from "@/lib/contractFormSnapshot";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { FileUploadVisual } from "@/components/ui/file-upload-visual";
import { Badge } from "@/components/ui/badge";
import { Label } from "@/components/ui/label";
import { Input } from "@/components/ui/input";
import PieceTypeSelect from "@/components/common/PieceTypeSelect";
import { supabase } from "@/integrations/supabase/client";

interface Props {
  formData: any;
  updateFormData: (data: any) => void;
  showIdentityAndContracts?: boolean;
  showSignedContract?: boolean;
  showAdditionalDocuments?: boolean;
  promotionActive?: any;
}

const conditionActive = (doc: any, formData: any) => {
  const condition = doc.condition || {};
  if (condition.relation === "mandataire" && formData.representant_type !== "mandataire") return false;
  if (condition.when === "representant_active") return Boolean(formData.has_representant);
  if (condition.when === "offre_plus") return /PLUS|DELEGUE|\+/i.test(String(formData.formule_code || "") + " " + String(formData.formule_nom || ""));
  if (condition.when === "necessaire") return Boolean(formData.document_securisation_necessaire);
  if (condition.when === "client_land") return Boolean(formData.offre?.necessite_foncier_client);
  if (condition.when === "acquisition") return Boolean(formData.offre?.contrat_acquisition_requis);
  return true;
};

export const EtapeDocumentsContratsDynamiques = ({ formData, updateFormData, showIdentityAndContracts = true, showSignedContract = true, showAdditionalDocuments = true, promotionActive = null }: Props) => {
  const [documents, setDocuments] = useState<any[]>([]);
  const [contracts, setContracts] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [showIdentityNumber, setShowIdentityNumber] = useState(false);
  const [baseOffer, setBaseOffer] = useState<any>(formData.offre || null);
  const [generatingContract, setGeneratingContract] = useState(false);
  const [generatedContractUrl, setGeneratedContractUrl] = useState("");
  const { toast } = useToast();
  const offerId = formData.offre_id || formData.offre?.id || null;
  const contractSnapshot = useMemo(() => buildContractFormSnapshot(formData, baseOffer, promotionActive), [formData, baseOffer, promotionActive]);
  const contractFingerprint = contractSnapshot?.fingerprint || "";
  const generatedContractIsCurrent = Boolean(contractFingerprint && formData.__generated_contract_fingerprint === contractFingerprint);
  const signatureOfferFamily = String(baseOffer?.famille_offre || formData.offre?.famille_offre || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
  const signatureOfferCode = String(baseOffer?.code || formData.offre?.code || "").toUpperCase();
  const supportedOfficialContractOffer = /PALMINVEST|TERRAPALM|PALMTERROIR/.test(signatureOfferFamily + " " + signatureOfferCode);
  const signatureMode = String(formData.contract_signature_mode || (supportedOfficialContractOffer ? "online" : "paper_scan"));

  useEffect(() => {
    let mounted = true;
    const load = async () => {
      if (!offerId) {
        setDocuments([]);
        setContracts([]);
        setBaseOffer(formData.offre || null);
        setLoading(false);
        return;
      }
      setLoading(true);
      const [{ data: docs, error: docsError }, { data: ctrs, error: contractsError }, { data: offerRow, error: offerError }] = await Promise.all([
        (supabase as any).from("offre_formulaire_documents").select("*").eq("offre_id", offerId).eq("actif", true).order("ordre"),
        (supabase as any).from("offre_formulaire_contrats").select("*").eq("offre_id", offerId).eq("actif", true),
        (supabase as any).from("offres").select("*").eq("id", offerId).maybeSingle(),
      ]);
      if (!mounted) return;
      setDocuments(docsError ? [] : docs || []);
      setContracts(contractsError ? [] : ctrs || []);
      setBaseOffer(offerError ? formData.offre || null : offerRow || formData.offre || null);
      setLoading(false);
    };
    void load();
    return () => { mounted = false; };
  }, [offerId]);

  const identityDocumentCodes = new Set(["client_piece_recto", "client_piece_verso", "client_photo_profil"]);
  const visibleDocuments = useMemo(
    () => documents.filter((doc) => !identityDocumentCodes.has(doc.code) && conditionActive(doc, formData)),
    [documents, formData.representant_type, formData.has_representant, formData.offre_code, formData.formule_code,
      formData.formule_nom, formData.document_securisation_necessaire, formData.offre?.necessite_foncier_client,
      formData.offre?.contrat_acquisition_requis]
  );

  const handleFileChange = (code: string, file: File | null, preview: string) => {
    updateFormData({ ["doc_" + code + "_file"]: file, ["doc_" + code + "_preview"]: preview });
  };

  useEffect(() => {
    if (!formData.__generated_contract_path) { setGeneratedContractUrl(""); return; }
    let mounted = true;
    void supabase.storage.from("contracts").createSignedUrl(formData.__generated_contract_path, 3600).then(({ data, error }) => {
      if (mounted && !error && data?.signedUrl) setGeneratedContractUrl(data.signedUrl);
    });
    return () => { mounted = false; };
  }, [formData.__generated_contract_path]);

  if (loading) return <div className="p-5 text-center text-sm text-muted-foreground">Chargement des pièces requises…</div>;

  const contractItems = contracts.length ? contracts : [{ type_contrat: "signe_client", obligatoire: true }];
  const generateContract = async () => {
    if (!contractSnapshot) {
      toast({ variant: "destructive", title: "Contrat non générable", description: "Vérifiez l’offre, la formule, la qualité juridique et la superficie avant de générer le document." });
      return;
    }
    setGeneratingContract(true);
    try {
      const sourceFormKey = String(formData.__contract_form_key || crypto.randomUUID());
      updateFormData({ __contract_form_key: sourceFormKey });
      const { data, error } = await supabase.functions.invoke("contract-workflow", {
        body: {
          action: "generate_from_form",
          source_form_key: sourceFormKey,
          existing_contract_id: formData.__generated_contract_id || null,
          contract_type: contractSnapshot.contractType,
          template_key: contractSnapshot.templateKey,
          subject_name: contractSnapshot.subjectName,
          subject_email: contractSnapshot.subjectEmail,
          subject_phone: contractSnapshot.subjectPhone,
          identity_type: contractSnapshot.identityType,
          identity_number: contractSnapshot.identityNumber,
          contract_data: contractSnapshot.contractData,
        },
      });
      if (error) throw error;
      if (data?.error) throw new Error(data.error);
      const cleared: Record<string, any> = {};
      contractItems.forEach((contract: any) => {
        const field = "contrat_" + contract.type_contrat;
        cleared[field + "_file"] = null;
        cleared[field + "_preview"] = "";
      });
      updateFormData({
        ...cleared,
        __generated_contract_id: data.record.id,
        __generated_contract_reference: data.record.reference,
        __generated_contract_path: data.generated_document_path,
        __generated_contract_fingerprint: contractFingerprint,
        __signed_contract_fingerprint: null,
      });
      setGeneratedContractUrl(data.signed_url || "");
      toast({ title: "Contrat généré", description: signatureMode === "paper_scan" ? "Téléchargez le PDF, faites-le signer sur papier, puis téléversez le scan PDF." : "Le PDF sera relié au client et disponible dans le module Contrats pour signature électronique." });
    } catch (error: any) {
      toast({ variant: "destructive", title: "Génération impossible", description: error?.message || "Le contrat n’a pas pu être généré." });
    } finally {
      setGeneratingContract(false);
    }
  };
  return (
    <div className="space-y-4">
      {showSignedContract && contractItems.length > 0 && (
        <Card>
          <CardHeader className="py-3"><CardTitle className="flex items-center gap-2"><FileText className="h-4 w-4"/>Génération du contrat officiel</CardTitle></CardHeader>
          <CardContent className="space-y-3">
            {contractSnapshot ? <>
              <p className="text-sm text-muted-foreground">Le contrat est construit à partir de l’offre, de la formule, des informations saisies et des montants calculés. Les clauses du modèle officiel et les tableaux personnalisés sont conservés dans le même PDF.</p>
              <div className="space-y-2">
                <Label>Mode de signature</Label>
                <Select value={signatureMode} onValueChange={(value) => updateFormData({ contract_signature_mode: value })}>
                  <SelectTrigger><SelectValue placeholder="Choisir le mode de signature"/></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="online">Signature électronique dans le CRM</SelectItem>
                    <SelectItem value="paper_scan">Signature papier puis scan PDF</SelectItem>
                  </SelectContent>
                </Select>
              </div>
              <Button type="button" className="w-full" disabled={generatingContract || !contractSnapshot} onClick={() => void generateContract()}>
                {generatingContract ? "Génération du contrat…" : formData.__generated_contract_path ? "Régénérer le contrat complet" : "Générer le contrat complet"}
              </Button>
              {formData.__generated_contract_path && <div className="rounded-md border p-3 space-y-2">
                <div className="flex items-center justify-between gap-2">
                  <p className="text-sm font-medium">{formData.__generated_contract_reference || "Contrat généré"}</p>
                  <Badge variant={generatedContractIsCurrent ? "default" : "destructive"}>{generatedContractIsCurrent ? "Données à jour" : "À régénérer"}</Badge>
                </div>
                {generatedContractUrl && <a className="inline-flex items-center gap-2 text-sm font-medium text-primary underline underline-offset-2" href={generatedContractUrl} target="_blank" rel="noreferrer"><Download className="h-4 w-4"/>Télécharger le contrat à signer (PDF)</a>}
                {!generatedContractIsCurrent && <p className="text-xs text-destructive">Les informations du dossier ont changé depuis la génération. Régénérez le contrat avant toute signature.</p>}
              </div>}
              <p className="text-xs text-muted-foreground">{signatureMode === "paper_scan" ? "Après signature papier, joignez le PDF signé dans le champ ci-dessous." : "Après enregistrement, retrouvez ce contrat dans le module Contrats pour recueillir la signature manuscrite numérique et le soumettre à validation."}</p>
            </> : <p className="text-sm text-destructive">Aucun modèle officiel compatible n’est disponible pour cette offre ou la formule n’est pas complètement renseignée. Aucun modèle de substitution ne sera utilisé.</p>}
          </CardContent>
        </Card>
      )}
      {showIdentityAndContracts && (formData.type_personne || "personne_physique") === "personne_physique" && (
        <Card>
          <CardHeader className="py-3"><CardTitle>Identité, photos du client et contrat</CardTitle></CardHeader>
          <CardContent className="space-y-3">
            <div className={`grid grid-cols-2 gap-2 ${formData.numero_piece || showIdentityNumber ? "sm:grid-cols-3" : "sm:grid-cols-2"}`}>
              <div className="min-w-0"><Label>Type de pièce *</Label><PieceTypeSelect value={formData.type_piece || ""} onChange={(value) => updateFormData({ type_piece: value })} /></div>
              <div className="min-w-0"><Label>Date de délivrance</Label><Input type="date" value={formData.date_delivrance_piece || ""} onChange={(event) => updateFormData({ date_delivrance_piece: event.target.value })} /></div>
              {(formData.numero_piece || showIdentityNumber) && (
                <div className="col-span-2 min-w-0 sm:col-span-1"><Label>Numéro de pièce *</Label><Input value={formData.numero_piece || ""} onChange={(event) => updateFormData({ numero_piece: event.target.value })} placeholder="Numéro détecté, modifiable" /></div>
              )}
            </div>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
              <div className="min-w-0"><FileUploadVisual label="Recto *" field="photo_piece_recto" accept=".pdf,image/jpeg,image/png" required currentFile={formData.photo_piece_recto_file || null} currentPreview={formData.photo_piece_recto_preview || ""} onFileChange={(field, file, preview) => updateFormData({ photo_piece_recto_file: file, photo_piece_recto_preview: preview })} onIdentityNumberDetected={(number) => { if (!String(formData.numero_piece || "").trim()) updateFormData({ numero_piece: number }); setShowIdentityNumber(true); }} identityDocumentType={formData.type_piece} /></div>
              <div className="min-w-0"><FileUploadVisual label="Verso *" field="photo_piece_verso" accept=".pdf,image/jpeg,image/png" required currentFile={formData.photo_piece_verso_file || null} currentPreview={formData.photo_piece_verso_preview || ""} onFileChange={(field, file, preview) => updateFormData({ photo_piece_verso_file: file, photo_piece_verso_preview: preview })} onIdentityNumberDetected={(number) => { if (!String(formData.numero_piece || "").trim()) updateFormData({ numero_piece: number }); setShowIdentityNumber(true); }} identityDocumentType={formData.type_piece} /></div>
              <div className="min-w-0"><FileUploadVisual label="Photo du client *" field="photo_profil" accept="image/*" required currentFile={formData.photo_profil_file || null} currentPreview={formData.photo_profil_preview || ""} onFileChange={(field, file, preview) => updateFormData({ photo_profil_file: file, photo_profil_preview: preview })} /></div>
              {showSignedContract && signatureMode === "paper_scan" && contractItems.map((contract: any) => {
                const field = "contrat_" + contract.type_contrat;
                return <div className="min-w-0" key={contract.id || contract.type_contrat}>
                  <FileUploadVisual label={contract.obligatoire ? "Contrat signé *" : "Contrat signé"} field={field} accept=".pdf" required={Boolean(contract.obligatoire)} currentFile={formData[field + "_file"] || null} currentPreview={formData[field + "_preview"] || ""} onFileChange={(name, file, preview) => updateFormData({ [field + "_file"]: file, [field + "_preview"]: preview, __signed_contract_fingerprint: file && generatedContractIsCurrent ? contractFingerprint : null })} />
                </div>;
              })}
            </div>
            {!formData.numero_piece && !showIdentityNumber && (formData.photo_piece_recto_file || formData.photo_piece_verso_file || formData.photo_piece_recto_preview || formData.photo_piece_verso_preview) && <button type="button" className="text-xs font-medium text-primary underline underline-offset-2" onClick={() => setShowIdentityNumber(true)}>Saisir le numéro manuellement</button>}
          </CardContent>
        </Card>
      )}
      {showSignedContract && (!showIdentityAndContracts || (formData.type_personne || "personne_physique") !== "personne_physique") && (
        <Card><CardContent className="grid grid-cols-2 gap-2 p-3 sm:grid-cols-4">
          {signatureMode === "paper_scan" && contractItems.map((contract: any) => {
            const field = "contrat_" + contract.type_contrat;
            return <div className="min-w-0" key={contract.id || contract.type_contrat}>
              <FileUploadVisual label={contract.obligatoire ? "Contrat signé *" : "Contrat signé"} field={field} accept=".pdf" required={Boolean(contract.obligatoire)} currentFile={formData[field + "_file"] || null} currentPreview={formData[field + "_preview"] || ""} onFileChange={(name, file, preview) => updateFormData({ [field + "_file"]: file, [field + "_preview"]: preview, __signed_contract_fingerprint: file && generatedContractIsCurrent ? contractFingerprint : null })} />
            </div>;
          })}
        </CardContent></Card>
      )}
      {showAdditionalDocuments && (
        <Card><CardHeader className="py-3"><CardTitle>Documents complémentaires</CardTitle></CardHeader><CardContent className="space-y-3">
          {visibleDocuments.length === 0 && <p className="text-sm text-muted-foreground">Aucune pièce supplémentaire à téléverser à cette étape.</p>}
          {visibleDocuments.map((doc) => {
            const required = Boolean(doc.obligatoire);
            return <div key={doc.code} className="rounded-lg border p-3 space-y-2">
              <div className="flex items-center justify-between gap-2"><p className="text-sm font-medium">{doc.libelle}</p><Badge variant={required ? "default" : "outline"}>{required ? "Obligatoire" : "Conditionnel"}</Badge></div>
              <FileUploadVisual label={required ? "Téléverser le fichier *" : "Téléverser le fichier"} field={doc.code} accept=".pdf,image/*" required={required} currentFile={formData["doc_" + doc.code + "_file"] || null} currentPreview={formData["doc_" + doc.code + "_preview"] || ""} onFileChange={(field, file, preview) => handleFileChange(doc.code, file, preview)} />
            </div>;
          })}
        </CardContent></Card>
      )}
    </div>
  );
};
