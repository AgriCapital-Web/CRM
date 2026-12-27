import { useEffect, useRef, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { resolveStorageUrl } from "@/utils/storage";
import { Loader2, ScanText } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Eye, X, Upload, FileText, Camera, Images } from "lucide-react";

const fileToDataUrl = (file: File) => new Promise<string>((resolve, reject) => {
  const reader = new FileReader();
  reader.onload = () => resolve(String(reader.result || ""));
  reader.onerror = () => reject(reader.error);
  reader.readAsDataURL(file);
});

interface FileUploadVisualProps {
  label: string;
  field: string;
  accept?: string;
  required?: boolean;
  currentFile?: File | null;
  currentPreview?: string;
  existingPreview?: string;
  onFileChange: (field: string, file: File | null, preview: string) => void;
  onIdentityNumberDetected?: (numero: string) => void;
  onIdentityDataDetected?: (data: { type_piece?: string; nom?: string; prenoms?: string; date_naissance?: string; lieu_naissance?: string; numero_piece?: string; confiance?: number }) => void;
  identityDocumentType?: string;
  silentOcr?: boolean;
  compact?: boolean;
}

export const FileUploadVisual = ({
  label,
  field,
  accept = "image/jpeg,image/png,application/pdf",
  required = false,
  currentFile,
  currentPreview,
  existingPreview,
  onFileChange,
  onIdentityNumberDetected,
  onIdentityDataDetected,
  identityDocumentType,
  silentOcr = false,
  compact = false,
}: FileUploadVisualProps) => {
  const [preview, setPreview] = useState<string>(currentPreview || existingPreview || "");
  const [existingCleared, setExistingCleared] = useState(false);
  const [ocrLoading, setOcrLoading] = useState(false);
  const [ocrMessage, setOcrMessage] = useState("");
  const [fileError, setFileError] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);
  const cameraInputRef = useRef<HTMLInputElement>(null);
  const galleryInputRef = useRef<HTMLInputElement>(null);
  const [pickerOpen, setPickerOpen] = useState(false);
  const readSequenceRef = useRef(0);

  useEffect(() => {
    setExistingCleared(false);
    if (!currentPreview) setPreview(existingPreview || "");
  }, [existingPreview]);

  useEffect(() => {
    let active = true;
    const source = currentPreview || existingPreview || "";
    if (existingCleared) return () => { active = false; };
    if (!source) { setPreview(""); return () => { active = false; }; }
    if (/^(https?:|data:|blob:)/i.test(source)) {
      setPreview(source);
      return () => { active = false; };
    }
    const fieldName = String(field || "").toLowerCase();
    const buckets = fieldName.includes("photo") || fieldName.includes("profil")
      ? ["photos-profils", "documents", "documents-fonciers", "pieces-identite"]
      : fieldName.includes("foncier") || fieldName.includes("croquis") || fieldName.includes("convention") || fieldName.includes("parcelle")
        ? ["documents-fonciers", "documents", "pieces-identite", "photos-profils"]
        : fieldName.includes("contrat") || fieldName.startsWith("doc_") || fieldName.includes("document") || fieldName.includes("rapport")
          ? ["documents", "documents-fonciers", "pieces-identite", "photos-profils"]
          : ["pieces-identite", "documents", "documents-fonciers", "photos-profils"];
    void (async () => {
      for (const bucket of buckets) {
        try {
          const url = await resolveStorageUrl(bucket, source);
          if (active && url) { setPreview(url); return; }
        } catch { /* essayer le compartiment correspondant au type de fichier */ }
      }
      if (active) setPreview("");
    })();
    return () => { active = false; };
  }, [currentPreview, existingPreview, existingCleared, field]);

  const handleFileSelect = (file: File | null) => {
    if (!file) return;
    setExistingCleared(true);
    const sequence = ++readSequenceRef.current;
    setFileError("");
    setOcrMessage("");
    onFileChange(field, file, "");
    const reader = new FileReader();
    reader.onload = () => {
      if (sequence !== readSequenceRef.current) return;
      const previewUrl = String(reader.result || "");
      setPreview(previewUrl);
      onFileChange(field, file, previewUrl);
    };
    reader.onerror = () => {
      if (sequence !== readSequenceRef.current) return;
      setFileError("Impossible de lire ce fichier. Réessayez avec un autre fichier.");
    };
    reader.readAsDataURL(file);

    if ((onIdentityNumberDetected || onIdentityDataDetected) && file.type.startsWith("image/")) {
      setOcrLoading(true);
      setOcrMessage("Lecture automatique de la pièce…");
      void fileToDataUrl(file).then(async (imageDataUrl) => {
        const { data, error } = await supabase.functions.invoke("analyze-id-document", {
          body: { imageDataUrl, documentType: identityDocumentType },
        });
        if (sequence !== readSequenceRef.current) return;
        if (!error && data?.success) {
          onIdentityDataDetected?.(data);
          if (data?.numero_piece) onIdentityNumberDetected?.(String(data.numero_piece));
          setOcrMessage(data?.numero_piece ? "Informations détectées automatiquement." : "Informations détectées. Vérifiez les champs complétés.");
        } else {
          setOcrMessage("Lecture automatique indisponible : vérifiez les informations manuellement.");
        }
      }).catch(() => {
        if (sequence === readSequenceRef.current) setOcrMessage("Lecture automatique indisponible : saisissez le numéro si nécessaire.");
      }).finally(() => {
        if (sequence === readSequenceRef.current) setOcrLoading(false);
      });
    }
  };

  const clearFile = () => {
    readSequenceRef.current += 1;
    setPreview("");
    setExistingCleared(true);
    setFileError("");
    setOcrLoading(false);
    setOcrMessage("");
    onFileChange(field, null, "");
    if (inputRef.current) inputRef.current.value = "";
  };

  const isPhotoField = /photo|profil/i.test(field);
  const handleInputChange = (event: React.ChangeEvent<HTMLInputElement>) => {
    event.stopPropagation();
    handleFileSelect(event.currentTarget.files?.[0] || null);
    event.currentTarget.value = "";
  };
  const openPicker = () => {
    if (isPhotoField) { setPickerOpen(true); return; }
    inputRef.current?.click();
  };
  const chooseCamera = () => { setPickerOpen(false); cameraInputRef.current?.click(); };
  const chooseGallery = () => { setPickerOpen(false); galleryInputRef.current?.click(); };
  const isImage = currentFile?.type?.startsWith("image/") || preview.startsWith("data:image") || /\.(?:jpe?g|png|webp|gif|bmp|avif)(?:[?#]|$)/i.test(preview);
  const isVideo = currentFile?.type?.startsWith("video/") || preview.startsWith("data:video") || /\.(?:mp4|webm|mov|m4v)(?:[?#]|$)/i.test(preview);
  const isPdf = currentFile?.type === "application/pdf" || preview.startsWith("data:application/pdf") || /\.pdf(?:[?#]|$)/i.test(preview);

  return (
    <div className={compact ? "space-y-1" : "space-y-2"}>
      <Label className="sr-only">{label} {required && "*"}</Label>
      <Input ref={inputRef} type="file" accept={accept} onChange={handleInputChange} className="hidden" id={`upload-${field}`} />
      {isPhotoField && <>
        <input ref={cameraInputRef} type="file" accept="image/*" capture="environment" onChange={handleInputChange} className="hidden" tabIndex={-1} aria-hidden="true"/>
        <input ref={galleryInputRef} type="file" accept="image/*" onChange={handleInputChange} className="hidden" tabIndex={-1} aria-hidden="true"/>
      </>}

      {!preview ? (
        <button type="button" aria-label={label} title={label} onClick={openPicker} className={`flex w-full items-center justify-center rounded-lg border-2 border-dashed ${compact ? "min-h-20 p-1" : isPhotoField ? "min-h-24 p-2" : "min-h-28 p-3"} text-center transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary`}>
          <span className="inline-flex h-9 w-9 items-center justify-center rounded-full border border-amber-600 bg-background text-amber-700 transition-colors hover:bg-amber-50">
            <Upload className="h-4 w-4" />
          </span>
        </button>
      ) : (
        <div className={`relative border rounded-lg ${compact ? "p-1" : "p-4"}`}>
          {isImage ? (
            <img src={preview} alt={`Aperçu : ${label}`} className={`w-full ${compact ? "h-20" : isPhotoField ? "h-28" : "h-48"} object-contain rounded`} />
          ) : isVideo ? (
            <video src={preview} controls className={`w-full ${compact ? "h-20" : "h-48"} object-contain rounded`} />
          ) : isPdf ? (
            <iframe src={preview} title={`Aperçu : ${label}`} className={`w-full ${compact ? "h-40" : "h-72"} rounded bg-background`} />
          ) : (
            <div className={`flex items-center justify-center ${compact ? "h-16" : "h-48"} bg-muted rounded`}>
              <div className="flex items-center justify-center">
                <FileText className={`${compact ? "h-6 w-6" : "h-12 w-12"} text-primary`} aria-hidden="true" />
              </div>
            </div>
          )}
          {ocrLoading && !silentOcr && <p className="mt-2 text-xs text-muted-foreground flex items-center justify-center gap-2"><Loader2 className="h-3 w-3 animate-spin" />{ocrMessage}</p>}
          {!ocrLoading && !silentOcr && ocrMessage && <p className="mt-2 text-xs text-muted-foreground flex items-center justify-center gap-2"><ScanText className="h-3 w-3" />{ocrMessage}</p>}
          <div className={`flex gap-1 ${compact ? "mt-1" : "mt-3"} justify-center`}>
            <button type="button" className="inline-flex h-9 w-9 items-center justify-center rounded-full border border-amber-600 bg-background text-amber-700 hover:bg-amber-50" aria-label="Remplacer le fichier" title="Remplacer le fichier" onClick={openPicker}><Upload className="h-4 w-4" /></button>
            <Button type="button" variant="outline" size="sm" className={compact || isPhotoField ? "h-7 w-7 p-0" : ""} aria-label="Visualiser" title="Visualiser" onClick={() => window.open(preview, "_blank", "noopener,noreferrer")}>
              <Eye className="h-4 w-4" />{!(compact || isPhotoField) && "Visualiser"}
            </Button>
            <Button type="button" variant="destructive" size="sm" className={compact || isPhotoField ? "h-7 w-7 p-0" : ""} aria-label="Supprimer" title="Supprimer" onClick={clearFile}>
              <X className="h-4 w-4" />{!(compact || isPhotoField) && "Supprimer"}
            </Button>
          </div>
        </div>
      )}
      {fileError && <p className="text-sm text-destructive">{fileError}</p>}
      {pickerOpen && isPhotoField && <div role="dialog" aria-modal="true" aria-label={`Choisir une source pour ${label}`} className="fixed inset-0 z-[100] flex items-center justify-center bg-black/45 p-4" onClick={() => setPickerOpen(false)}>
        <div className="flex items-center gap-4 rounded-2xl border bg-background p-5 shadow-2xl" onClick={event => event.stopPropagation()}>
          <button type="button" onClick={chooseCamera} aria-label="Prendre une photo avec la caméra" title="Caméra" className="flex h-14 w-14 items-center justify-center rounded-xl border bg-muted/30 text-foreground transition-colors hover:border-primary hover:bg-primary/10 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary"><Camera className="h-6 w-6"/><span className="sr-only">Caméra</span></button>
          <button type="button" onClick={chooseGallery} aria-label="Choisir une photo ou un fichier" title="Galerie ou fichiers" className="flex h-14 w-14 items-center justify-center rounded-xl border bg-muted/30 text-foreground transition-colors hover:border-primary hover:bg-primary/10 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary"><Images className="h-6 w-6"/><span className="sr-only">Galerie ou fichiers</span></button>
        </div>
      </div>}
    </div>
  );
};

export default FileUploadVisual;
