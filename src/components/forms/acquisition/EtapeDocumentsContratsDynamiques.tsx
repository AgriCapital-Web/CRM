import { useEffect, useMemo, useState } from "react";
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

export const EtapeDocumentsContratsDynamiques = ({ formData, updateFormData, showIdentityAndContracts = true, showSignedContract = true, showAdditionalDocuments = true }: Props) => {
  const [documents, setDocuments] = useState<any[]>([]);
  const [contracts, setContracts] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [showIdentityNumber, setShowIdentityNumber] = useState(false);

  useEffect(() => {
    let mounted = true;
    const load = async () => {
      if (!formData.offre_id) {
        setDocuments([]);
        setContracts([]);
        setLoading(false);
        return;
      }
      setLoading(true);
      const [{ data: docs, error: docsError }, { data: ctrs, error: contractsError }] = await Promise.all([
        (supabase as any).from("offre_formulaire_documents").select("*").eq("offre_id", formData.offre_id).eq("actif", true).order("ordre"),
        (supabase as any).from("offre_formulaire_contrats").select("*").eq("offre_id", formData.offre_id).eq("actif", true),
      ]);
      if (!mounted) return;
      setDocuments(docsError ? [] : docs || []);
      setContracts(contractsError ? [] : ctrs || []);
      setLoading(false);
    };
    void load();
    return () => { mounted = false; };
  }, [formData.offre_id]);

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

  if (loading) return <div className="p-5 text-center text-sm text-muted-foreground">Chargement des pièces requises…</div>;

  const contractItems = contracts.length ? contracts : [{ type_contrat: "signe_client", obligatoire: true }];
  return (
    <div className="space-y-4">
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
              {showSignedContract && contractItems.map((contract: any) => {
                const field = "contrat_" + contract.type_contrat;
                return <div className="min-w-0" key={contract.id || contract.type_contrat}>
                  <FileUploadVisual label={contract.obligatoire ? "Contrat signé *" : "Contrat signé"} field={field} accept=".pdf,image/*" required={Boolean(contract.obligatoire)} currentFile={formData[field + "_file"] || null} currentPreview={formData[field + "_preview"] || ""} onFileChange={(name, file, preview) => updateFormData({ [field + "_file"]: file, [field + "_preview"]: preview })} />
                </div>;
              })}
            </div>
            {!formData.numero_piece && !showIdentityNumber && (formData.photo_piece_recto_file || formData.photo_piece_verso_file || formData.photo_piece_recto_preview || formData.photo_piece_verso_preview) && <button type="button" className="text-xs font-medium text-primary underline underline-offset-2" onClick={() => setShowIdentityNumber(true)}>Saisir le numéro manuellement</button>}
          </CardContent>
        </Card>
      )}
      {showSignedContract && (!showIdentityAndContracts || (formData.type_personne || "personne_physique") !== "personne_physique") && (
        <Card><CardContent className="grid grid-cols-2 gap-2 p-3 sm:grid-cols-4">
          {contractItems.map((contract: any) => {
            const field = "contrat_" + contract.type_contrat;
            return <div className="min-w-0" key={contract.id || contract.type_contrat}>
              <FileUploadVisual label={contract.obligatoire ? "Contrat signé *" : "Contrat signé"} field={field} accept=".pdf,image/*" required={Boolean(contract.obligatoire)} currentFile={formData[field + "_file"] || null} currentPreview={formData[field + "_preview"] || ""} onFileChange={(name, file, preview) => updateFormData({ [field + "_file"]: file, [field + "_preview"]: preview })} />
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
