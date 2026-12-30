import { useEffect, useMemo, useState } from "react";
import { Button } from "@/components/ui/button";
import { useToast } from "@/hooks/use-toast";
import { Download, FileText } from "lucide-react";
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
  const representativeActive = Boolean(formData.has_representant || ["personne_morale", "famille_informelle"].includes(formData.type_personne));
  if (condition.when === "representant_active" && !representativeActive) return false;
  if (condition.when === "organisation_active" && formData.type_personne !== "personne_morale") return false;
  if (condition.when === "organisation_nature" && (!["personne_morale", "famille_informelle"].includes(String(formData.type_personne || "")) || (condition.nature_organisation_code && condition.nature_organisation_code !== formData.nature_organisation_code))) return false;
  if (condition.relation === "mandataire" && formData.representant_type !== "mandataire") return false;
  if (condition.signature_mode && condition.signature_mode !== String(formData.contract_signature_mode || "online")) return false;
  if (condition.when === "offre_plus" && !/PLUS|DELEGUE|\+/i.test(String(formData.formule_code || "") + " " + String(formData.formule_nom || ""))) return false;
  if (condition.when === "necessaire" && !formData.document_securisation_necessaire) return false;
  if (condition.when === "client_land" && !formData.offre?.necessite_foncier_client) return false;
  if (condition.when === "acquisition" && !formData.offre?.contrat_acquisition_requis) return false;
  return true;
};

export const EtapeDocumentsContratsDynamiques = ({ formData, updateFormData, showIdentityAndContracts = true, showSignedContract = true, showAdditionalDocuments = true, promotionActive = null }: Props) => {
  const [documents, setDocuments] = useState<any[]>([]);
  const [contracts, setContracts] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [baseOffer, setBaseOffer] = useState<any>(formData.offre || null);
  const [generatingContract, setGeneratingContract] = useState(false);
  const [generatedContractUrl, setGeneratedContractUrl] = useState("");
  const { toast } = useToast();
  const offerId = formData.offre_id || formData.offre?.id || null;
  const contractSnapshot = useMemo(() => buildContractFormSnapshot(formData, baseOffer, promotionActive), [formData, baseOffer, promotionActive]);
  const contractFingerprint = contractSnapshot?.fingerprint || "";
  const signatureMode = String(formData.contract_signature_mode || "online");
  const contractSnapshotIssue = useMemo(() => {
    if (!baseOffer?.id) return "L’offre sélectionnée n’est pas encore chargée.";
    const formulaList = Array.isArray(baseOffer.formules_configuration) ? baseOffer.formules_configuration : [];
    const savedFormula = formData.offre_snapshot?.formula?.configuration || formData.formule_configuration || null;
    const formula = formulaList.find((item:any) => item.code === formData.formule_code)
      || (savedFormula?.code === formData.formule_code ? savedFormula : null);
    if (!formData.formule_code || !formula) return "Sélectionnez une formule officielle pour cette offre.";
    if (!(Number(formData.superficie_prevue) > 0)) return "Renseignez la superficie contractuelle.";
    const personType = String(formData.type_personne || "personne_physique");
    if (personType === "personne_physique" && (!formData.type_piece || !String(formData.numero_piece || "").trim())) return "Le modèle officiel est disponible. Renseignez le type et le numéro de la pièce d’identité du client.";
    if ((personType === "personne_morale" || personType === "famille_informelle") && !String(formData.nature_organisation_code || "").trim()) return "Renseignez la nature juridique du client pour établir le contrat.";
    if (personType === "personne_physique" && !String(formData.nom || formData.nom_complet || "").trim()) return "Renseignez le nom du client.";
    if ((personType === "personne_morale" || personType === "famille_informelle") && !String(formData.denomination_sociale || formData.nom_complet || "").trim()) return "Renseignez la dénomination du client.";
    return "Les tarifs historiques de cette formule sont incomplets. Vérifiez la configuration contractuelle de l’offre.";
  }, [baseOffer, formData.formule_code, formData.formule_configuration, formData.offre_snapshot, formData.superficie_prevue, formData.type_personne, formData.type_piece, formData.numero_piece, formData.nature_organisation_code, formData.nom, formData.nom_complet, formData.prenoms, formData.denomination_sociale]);
  const generatedContractIsCurrent = Boolean(contractFingerprint && formData.__generated_contract_fingerprint === contractFingerprint && (signatureMode !== "online" || (formData.client_signature_data_url && formData.__generated_signature_data_url === formData.client_signature_data_url)));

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

  const identityDocumentCodes = new Set([
    "client_piece_recto", "client_piece_verso", "client_photo_profil",
    "representant_piece_recto", "representant_piece_verso", "representant_photo_profil",
    "procuration_representant",
  ]);
  const visibleDocuments = useMemo(
    () => documents.filter((doc) => !identityDocumentCodes.has(doc.code) && conditionActive(doc, formData)),
    [documents, formData.representant_type, formData.has_representant, formData.type_personne, formData.nature_organisation_code,
      formData.contract_signature_mode, formData.offre_code, formData.formule_code, formData.formule_nom,
      formData.document_securisation_necessaire, formData.offre?.necessite_foncier_client,
      formData.offre?.contrat_acquisition_requis]
  );

  const handleFileChange = (code: string, file: File | null, preview: string) => {
    updateFormData({ ["doc_" + code + "_file"]: file, ["doc_" + code + "_preview"]: preview });
  };

  useEffect(() => {
    if (!formData.__generated_contract_path) { setGeneratedContractUrl(""); return; }
    if (formData.__public_mode) return;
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
    if (signatureMode === "online" && !formData.client_signature_data_url) {
      toast({ variant: "destructive", title: "Signature manquante", description: "Le signataire doit apposer sa signature à l’étape 2 avant la génération du contrat." });
      return;
    }
    setGeneratingContract(true);
    try {
      const sourceFormKey = String(formData.__contract_form_key || crypto.randomUUID());
      updateFormData({ __contract_form_key: sourceFormKey });
      const { data, error } = await supabase.functions.invoke(formData.__public_mode ? "public-acquisition" : "contract-workflow", {
        body: {
          action: formData.__public_mode ? "generate_contract" : "generate_from_form",
          intake_mode: signatureMode,
          signature_data_url: signatureMode === "online" ? formData.client_signature_data_url : null,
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
        __generated_signature_data_url: signatureMode === "online" ? formData.client_signature_data_url : null,
        client_signature_path: data.record.signature_path || null,
        __signed_contract_fingerprint: null,
      });
      setGeneratedContractUrl(data.signed_url || "");
      toast({ title: "Contrat généré", description: signatureMode === "paper_scan" ? "Le contrat complet est prêt à être prévisualisé, imprimé et signé physiquement." : "Le PDF complet contient la signature électronique recueillie à l’étape 2. Prévisualisez-le avant de valider le dossier." });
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
              
              <div className="rounded-md border bg-muted/30 p-3 text-sm">
                <Label>Mode de signature</Label>
                <p className="mt-1 font-medium">{signatureMode === "online" ? "Signature électronique" : "Signature physique"}</p>
              </div>
              <Button type="button" className="w-full" disabled={generatingContract || !contractSnapshot || (signatureMode === "online" && !formData.client_signature_data_url)} onClick={() => void generateContract()}>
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
              <p className="text-xs text-muted-foreground">{signatureMode === "paper_scan" ? "Après signature papier, joignez le PDF signé dans le champ ci-dessous." : "La signature enregistrée à l’étape 2 est intégrée au PDF. Prévisualisez le document complet avant de confirmer."}</p>
            </> : <p className="text-sm text-destructive">{contractSnapshotIssue}</p>}
          </CardContent>
        </Card>
      )}
      {showIdentityAndContracts && (formData.type_personne || "personne_physique") === "personne_physique" && (
        <Card>
          <CardHeader className="py-3"><CardTitle>{showSignedContract ? "Identité, photos du client et contrat" : "Identité et photos du client"}</CardTitle></CardHeader>
          <CardContent className="space-y-3">
            <div className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-2">
              <div className="min-w-0 space-y-3">
                <div className="min-w-0"><Label>Type de pièce *</Label><PieceTypeSelect value={formData.type_piece || ""} onChange={(value) => updateFormData({ type_piece: value })} /></div>
                <div className="min-w-0"><Label>Numéro de pièce *</Label><Input value={formData.numero_piece || ""} onChange={(event) => updateFormData({ numero_piece: event.target.value })} placeholder="Numéro de pièce" /></div>
                <div className="min-w-0"><Label>Date de délivrance</Label><Input type="date" value={formData.date_delivrance_piece || ""} onChange={(event) => updateFormData({ date_delivrance_piece: event.target.value })} /></div>
              </div>
              <div className="grid min-w-0 grid-cols-1 gap-2 min-[560px]:grid-cols-2">
                <div className="min-w-0"><FileUploadVisual label="Recto *" field="photo_piece_recto" accept=".pdf,image/jpeg,image/png" required currentFile={formData.photo_piece_recto_file || null} currentPreview={formData.photo_piece_recto_preview || ""} onFileChange={(field, file, preview) => updateFormData({ photo_piece_recto_file: file, photo_piece_recto_preview: preview })} onIdentityDataDetected={(data) => { const patch:any={}; for (const [source,target] of [["type_piece","type_piece"],["nom","nom"],["prenoms","prenoms"],["date_naissance","date_naissance"],["lieu_naissance","lieu_naissance"],["numero_piece","numero_piece"]] as const) if (data[source] && !String(formData[target] || "").trim()) patch[target]=data[source]; if(Object.keys(patch).length) updateFormData(patch); }} identityDocumentType={formData.type_piece} silentOcr /></div>
                <div className="min-w-0"><FileUploadVisual label="Verso *" field="photo_piece_verso" accept=".pdf,image/jpeg,image/png" required currentFile={formData.photo_piece_verso_file || null} currentPreview={formData.photo_piece_verso_preview || ""} onFileChange={(field, file, preview) => updateFormData({ photo_piece_verso_file: file, photo_piece_verso_preview: preview })} identityDocumentType={formData.type_piece} silentOcr /></div>
              </div>
            </div>
            <div className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2">
              <div className="min-w-0"><FileUploadVisual label="Photo du client *" field="photo_profil" accept="image/*" required currentFile={formData.photo_profil_file || null} currentPreview={formData.photo_profil_preview || ""} onFileChange={(field, file, preview) => updateFormData({ photo_profil_file: file, photo_profil_preview: preview })} /></div>
              {showSignedContract && signatureMode === "paper_scan" && contractItems.map((contract: any) => {
                const field = "contrat_" + contract.type_contrat;
                return <div className="min-w-0" key={contract.id || contract.type_contrat}>
                  <FileUploadVisual label={contract.obligatoire ? "Contrat signé *" : "Contrat signé"} field={field} accept=".pdf" required={Boolean(contract.obligatoire)} currentFile={formData[field + "_file"] || null} currentPreview={formData[field + "_preview"] || ""} onFileChange={(name, file, preview) => updateFormData({ [field + "_file"]: file, [field + "_preview"]: preview, __signed_contract_fingerprint: file && generatedContractIsCurrent ? contractFingerprint : null })} />
                </div>;
              })}
            </div>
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
