/**
 * Lecture des pièces d'identité dans le navigateur, sans clé ni service externe.
 * Le moteur (Tesseract) est hébergé par AgriCapital dans /ocr (installé par le workflow « vendor-ocr-assets »).
 */
export type IdentityReading = {
  success: boolean; error?: string; type_piece: string; nom: string; prenoms: string;
  date_naissance: string; lieu_naissance: string; numero_piece: string; date_delivrance?: string;
  confiance: number; confirmation_requise: true;
};

let enginePromise: Promise<any> | null = null;
let workerPromise: Promise<any> | null = null;

const loadEngine = () => {
  if ((window as any).Tesseract) return Promise.resolve((window as any).Tesseract);
  enginePromise ||= new Promise((resolve, reject) => {
    const script = document.createElement("script");
    script.src = "/ocr/tesseract.min.js";
    script.async = true;
    script.onload = () => resolve((window as any).Tesseract);
    script.onerror = () => { enginePromise = null; reject(new Error("Moteur de lecture indisponible")); };
    document.head.appendChild(script);
  });
  return enginePromise;
};

const getWorker = () => {
  workerPromise ||= loadEngine().then(async (T) => {
    const options = { workerPath: "/ocr/worker.min.js", langPath: "/ocr/lang", gzip: true, workerBlobURL: false, logger: () => undefined };
    try {
      return await T.createWorker("fra", 1, { ...options, corePath: "/ocr/tesseract-core-simd-lstm.wasm.js" });
    } catch {
      // Repli compatible avec les appareils qui ne prennent pas en charge SIMD.
      return await T.createWorker("fra", 1, { ...options, corePath: "/ocr/tesseract-core-lstm.wasm.js" });
    }
  }).catch((error) => { workerPromise = null; throw error; });
  return workerPromise;
};

const toIso = (value: string) => {
  const match = value.match(/(\d{1,2})\s*[./\-\s]\s*(\d{1,2})\s*[./\-\s]\s*(\d{4})/);
  if (!match) return "";
  const [, d, m, y] = match;
  const day = Number(d), month = Number(m), year = Number(y);
  if (month < 1 || month > 12 || day < 1 || day > 31 || year < 1900 || year > new Date().getFullYear()) return "";
  return `${y}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
};

const clean = (value: string) => value.replace(/[^A-Za-zÀ-ÿ'’\- ]/g, " ").replace(/\s+/g, " ").trim().toLocaleUpperCase("fr-FR");

export const parseIdentityText = (raw: string, documentType?: string): IdentityReading => {
  const text = raw.replace(/\r/g, "");
  const lines = text.split("\n").map((line) => line.trim()).filter(Boolean);
  const upper = text.toLocaleUpperCase("fr-FR");
  const after = (labels: RegExp) => {
    for (let i = 0; i < lines.length; i++) {
      const m = lines[i].match(labels);
      if (!m) continue;
      const same = clean(lines[i].slice((m.index || 0) + m[0].length));
      if (same.length >= 2) return same;
      const next = clean(lines[i + 1] || "");
      if (next.length >= 2) return next;
    }
    return "";
  };
  const nom = after(/\bNOM\b\s*[:.]?/i);
  const prenoms = after(/\bPR[EÉ]NOMS?\b\s*[:.]?/i);
  const lieuLabel = after(/LIEU\s+DE\s+NAISSANCE\s*[:.]?/i);
  const lieuInline = (() => {
    for (const line of lines) {
      const m = line.match(/\d{4}\s*(?:[AÀ]|AU|A)\s+([A-Za-zÀ-ÿ'’\- ]{2,})$/i) || line.match(/N[EÉ]\(?E?\)?\s+LE.*?\s[AÀ]\s+([A-Za-zÀ-ÿ'’\- ]{2,})$/i);
      if (m) return clean(m[1]);
    }
    return "";
  })();
  const lieu = lieuLabel || lieuInline;
  const birthLine = lines.find((line) => /N[EÉ]\(?E?\)?\s+LE|DATE\s+DE\s+NAISSANCE/i.test(line)) || "";
  const date_naissance = toIso(birthLine) || toIso(text);
  const delivLine = lines.find((line) => /D[EÉ]LIVR|[EÉ]MIS|EXPIR/i.test(line)) || "";
  const date_delivrance = /D[EÉ]LIVR|[EÉ]MIS/i.test(delivLine) ? toIso(delivLine) : "";
  const numbers = Array.from(text.replace(/[Oo]/g, (c, i, s) => (/\d/.test(s[i - 1] || "") || /\d/.test(s[i + 1] || "") ? "0" : c)).matchAll(/\b([A-Z]{1,3}\s?-?\s?\d[\d ]{6,14}\d)\b/g)).map((m) => m[1].replace(/\s+/g, ""));
  const numero_piece = numbers.sort((a, b) => b.length - a.length)[0] || "";
  const type_piece = /PASSEPORT|PASSPORT/.test(upper) ? "passeport"
    : /CONSULAIRE/.test(upper) ? "carte_consulaire"
    : /ATTESTATION/.test(upper) ? "attestation"
    : /CARTE\s+NATIONALE|IDENTIT/.test(upper) || documentType === "cni" ? "cni" : (documentType || "");
  const found = [nom, prenoms, date_naissance, lieu, numero_piece].filter(Boolean).length;
  return {
    success: found > 0, type_piece, nom, prenoms, date_naissance, lieu_naissance: lieu, numero_piece, date_delivrance,
    confiance: Math.round((found / 5) * 100) / 100, confirmation_requise: true,
  };
};

const prepareImage = (dataUrl: string) => new Promise<string>((resolve) => {
  const image = new Image();
  image.onload = () => {
    const scale = Math.min(2, 1800 / Math.max(image.width, image.height)) || 1;
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(image.width * Math.max(scale, 1)); canvas.height = Math.round(image.height * Math.max(scale, 1));
    const ctx = canvas.getContext("2d");
    if (!ctx) { resolve(dataUrl); return; }
    ctx.filter = "grayscale(1) contrast(1.35)";
    ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
    resolve(canvas.toDataURL("image/png"));
  };
  image.onerror = () => resolve(dataUrl);
  image.src = dataUrl;
});

export async function analyzeIdentityImage(imageDataUrl: string, documentType?: string): Promise<IdentityReading> {
  try {
    const worker = await getWorker();
    const { data } = await worker.recognize(await prepareImage(imageDataUrl));
    return parseIdentityText(String(data?.text || ""), documentType);
  } catch (error) {
    return { success: false, error: error instanceof Error ? error.message : "Lecture impossible", type_piece: "", nom: "", prenoms: "", date_naissance: "", lieu_naissance: "", numero_piece: "", confiance: 0, confirmation_requise: true };
  }
}
