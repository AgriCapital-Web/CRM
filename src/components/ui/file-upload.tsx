import { useEffect, useRef, useState } from "react";
import { FileText } from "lucide-react";

interface FileUploadProps {
  onFileSelect: (file: File) => void;
  accept?: string;
  maxSize?: number;
  currentFile?: string;
  onRemove?: () => void;
  label?: string;
  disabled?: boolean;
}

const FileUpload = ({ onFileSelect, accept = "image/*,application/pdf", maxSize = 5 * 1024 * 1024, currentFile, onRemove, label = "Choisir un fichier", disabled = false }: FileUploadProps) => {
  const inputRef = useRef<HTMLInputElement>(null);
  const [error, setError] = useState("");
  const [preview, setPreview] = useState("");
  const [previewType, setPreviewType] = useState("");
  useEffect(() => () => { if (preview.startsWith("blob:")) URL.revokeObjectURL(preview); }, [preview]);
  const handleFileChange = (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.currentTarget.files?.[0];
    setError("");
    if (!file) return;
    const maxSizeBytes = maxSize <= 100 ? maxSize * 1024 * 1024 : maxSize;
    if (file.size > maxSizeBytes) { setError(`Fichier trop volumineux (max. ${Math.round(maxSizeBytes / 1024 / 1024)} Mo).`); event.currentTarget.value = ""; return; }
    setPreviewType(file.type || "application/octet-stream");
    setPreview(URL.createObjectURL(file));
    onFileSelect(file);
    event.currentTarget.value = "";
  };
  const handleRemove = () => { if (inputRef.current) inputRef.current.value = ""; setError(""); setPreview(""); setPreviewType(""); onRemove?.(); };
  return (
    <div data-upload-field="true" className="w-full min-w-0 space-y-1">
      <input ref={inputRef} type="file" accept={accept} onChange={handleFileChange} className="hidden" disabled={disabled} />
      <button type="button" onClick={() => inputRef.current?.click()} disabled={disabled} aria-label={label} title={label} className="block h-20 w-full overflow-hidden rounded-xl border border-border bg-muted/20 transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary disabled:cursor-not-allowed">
        {preview && previewType.startsWith("image/") ? <img src={preview} alt={label} className="h-full w-full rounded-xl object-cover" /> : previewType.startsWith("video/") ? <video src={preview} className="h-full w-full rounded-xl object-cover" /> : preview || currentFile ? <span className="flex h-full w-full items-center justify-center"><FileText className="h-7 w-7 text-muted-foreground" aria-hidden="true" /></span> : null}
      </button>
      <button type="button" onClick={handleRemove} disabled={disabled || (!preview && !currentFile)} className="sr-only" aria-label="Retirer le fichier" />
      {error && <p className="text-xs text-destructive">{error}</p>}
    </div>
  );
};
export default FileUpload;
