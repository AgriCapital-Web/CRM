import { useEffect, useRef, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { resolveStorageUrl } from "@/utils/storage";
import { Label } from "@/components/ui/label";
import { FileText, UserRound } from "lucide-react";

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
  accept = "image/*,application/pdf",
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

  const handleInputChange = (event: React.ChangeEvent<HTMLInputElement>) => {
    event.stopPropagation();
    handleFileSelect(event.currentTarget.files?.[0] || null);
    event.currentTarget.value = "";
  };
  const openPicker = () => inputRef.current?.click();
  const isImage = currentFile?.type?.startsWith("image/") || preview.startsWith("data:image") || /\.(?:jpe?g|png|webp|gif|bmp|avif)(?:[?#]|$)/i.test(preview);
  const isVideo = currentFile?.type?.startsWith("video/") || preview.startsWith("data:video") || /\.(?:mp4|webm|mov|m4v)(?:[?#]|$)/i.test(preview);

  return (
    <div data-upload-field="true" data-compact={compact ? "true" : "false"} className="w-full min-w-0">
      <Label className="sr-only">{label} {required && "*"}</Label>
      <input ref={inputRef} type="file" accept={field.toLowerCase().includes("profil") ? "image/*" : accept} onChange={handleInputChange} className="hidden" id={`upload-${field}`} />
      <button type="button" aria-label={label} title={label} onClick={openPicker} className="block aspect-[4/3] min-h-20 max-h-28 w-full overflow-hidden rounded-xl border border-border bg-muted/20 transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
        {preview ? (isImage ? <img src={preview} alt={`Aperçu : ${label}`} className="h-full w-full rounded-xl object-cover" /> : isVideo ? <video src={preview} className="h-full w-full rounded-xl object-cover" /> : <span className="flex h-full w-full items-center justify-center"><FileText className="h-7 w-7 text-muted-foreground" aria-hidden="true" /></span>)  : currentFile ? <span className="flex h-full w-full items-center justify-center"><FileText className="h-8 w-8 text-muted-foreground" aria-hidden="true" /></span> : (field.toLowerCase().includes("photo") || field.toLowerCase().includes("profil") || field.toLowerCase().includes("portrait")) ? <span className="flex h-full w-full items-center justify-center"><UserRound className="h-10 w-10 text-muted-foreground/70" aria-hidden="true" /></span> : <span className="flex h-full w-full items-center justify-center"><FileText className="h-9 w-9 text-muted-foreground/70" aria-hidden="true" /></span>}
      </button>
      {fileError && <p className="mt-1 text-xs text-destructive">{fileError}</p>}
      {!silentOcr && <span className="sr-only" aria-live="polite">{ocrLoading ? "Lecture automatique en cours." : ocrMessage}</span>}
    </div>
  );
};

export default FileUploadVisual;
