// Moteur interne : pose les valeurs sur le PDF vierge officiel. Aucune API externe.
import { PDFDocument, PDFFont, PDFPage, rgb, BlendMode, PDFImage } from 'npm:pdf-lib@1.17.1';
import fontkit from 'npm:@pdf-lib/fontkit@1.1.1';

export type ContractData = Record<string, string | number | boolean | string[] | null | undefined>;
export interface ContractImages {
  photo?: Uint8Array;
  signatures?: Record<string, Uint8Array | undefined>; // signataire, cotitulaire, mandataire, mobilisateur, chefVillage, temoin1, temoin2
  annexes?: { titre: string; image: Uint8Array }[];    // pièces d'identité, etc.
}
type Field = { key: string; type: 'text' | 'check' | 'cell'; page: number; x: number; y: number; w: number; size: number };
type Box = { page: number; x: number; y: number; w: number; h: number };
export type TemplateMap = { fields: Field[]; signatures: Record<string, Box>; photo: Box | null };

const BLUE = rgb(0.03, 0.18, 0.82);

async function embed(doc: PDFDocument, b: Uint8Array): Promise<PDFImage> {
  if (b[0] === 0x89 && b[1] === 0x50) return doc.embedPng(b);
  if (b[0] === 0xff && b[1] === 0xd8) return doc.embedJpg(b);
  throw new Error('Image non prise en charge (PNG ou JPEG uniquement)');
}

function resolve(data: ContractData, key: string): string {
  const [base, part] = key.split(/\.(d|m|y1|y)$/);
  const v = data[base];
  if (v === undefined || v === null || v === '') return '';
  if (!part) return String(v).replace(/^(\d{4})-(\d{2})-(\d{2})$/, '$3/$2/$1');
  const iso = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(v));
  if (!iso) throw new Error(`Date invalide pour ${base} : attendu AAAA-MM-JJ`);
  return part === 'd' ? iso[3] : part === 'm' ? iso[2] : part === 'y' ? iso[1] : iso[1].slice(3);
}

function write(page: PDFPage, font: PDFFont, raw: string, f: Field) {
  // Retire les caractères absents de la police (émojis, etc.)
  const supported = new Set(font.getCharacterSet());
  let text = [...raw.replace(/[\u00a0\u202f\n\r\t]/g, ' ')].filter(c => supported.has(c.codePointAt(0)!)).join('').trim();
  if (!text) return;
  let size = 10.5;
  const max = f.w + (f.type === 'cell' ? 0 : 2);
  // Blancs courts : un numéro ivoirien s'écrit sans indicatif, puis sans espaces si nécessaire.
  if (/telephone/i.test(f.key) && font.widthOfTextAtSize(text, 8) > max) text = text.replace(/^\+225\s*/, '');
  if (/telephone/i.test(f.key) && font.widthOfTextAtSize(text, 7) > max) text = text.replace(/\s/g, '');
  while (size > 5.5 && font.widthOfTextAtSize(text, size) > max) size -= 0.25;
  if (font.widthOfTextAtSize(text, size) > max) throw new Error(`Valeur trop longue pour le champ « ${f.key} » : ${text}`);
  const w = font.widthOfTextAtSize(text, size);
  const x = f.type === 'cell' || f.w < 45 ? f.x + Math.max(0, (f.w - w) / 2) : f.x + Math.max(0, Math.min(3, f.w - w));
  page.drawText(text, { x, y: f.y + 2, size, font, color: BLUE });
}

export async function generateContract(
  templatePdf: Uint8Array, map: TemplateMap, fontBytes: Uint8Array,
  data: ContractData, images: ContractImages = {}, journal = '',
): Promise<Uint8Array> {
  const doc = await PDFDocument.load(templatePdf);
  doc.registerFontkit(fontkit);
  const font = await doc.embedFont(fontBytes); // police complète : le sous-ensemble casse certains glyphes
  const pages = doc.getPages();

  for (const f of map.fields) {
    const page = pages[f.page];
    if (f.type === 'check') {
      const [k, expected] = f.key.split('=');
      const v = data[k];
      const on = expected === undefined ? !!v : Array.isArray(v) ? v.includes(expected) : v === expected;
      if (!on) continue;
      const x = f.x + 0.5, y = f.y + 1, s = Math.max(5, f.w - 1);
      const line = { thickness: 1.2, color: BLUE };
      page.drawLine({ start: { x, y }, end: { x: x + s, y: y + s }, ...line });
      page.drawLine({ start: { x, y: y + s }, end: { x: x + s, y }, ...line });
    } else {
      write(page, font, resolve(data, f.key), f);
    }
  }

  if (images.photo && map.photo) {
    const p = map.photo, img = await embed(doc, images.photo);
    const s = img.scaleToFit(p.w, p.h);
    pages[p.page].drawImage(img, {
      x: p.x + p.w - s.width, y: p.y + p.h - s.height, width: s.width, height: s.height,
      opacity: 0.24, blendMode: BlendMode.Multiply, // filigrane : le texte reste lisible
    });
  }

  for (const [role, b] of Object.entries(map.signatures)) {
    const bytes = images.signatures?.[role];
    if (!bytes) continue;
    const img = await embed(doc, bytes), s = img.scaleToFit(b.w, b.h - 18);
    const nameKey = role === 'signataire' ? (data.representant ? 'representant' : 'nom') : role === 'mandataire' ? 'mandataire.nom' : `${role}Nom`;
    write(pages[b.page], font, String(data[nameKey] ?? ''), { key: nameKey, type: 'cell', page: b.page, x: b.x, y: b.y - 2, w: b.w, size: 9 });
    pages[b.page].drawText('Lu et approuvé', { x: b.x + (b.w - font.widthOfTextAtSize('Lu et approuvé', 8.5)) / 2, y: b.y + b.h - 7, size: 8.5, font, color: BLUE });
    pages[b.page].drawImage(img, { x: b.x + (b.w - s.width) / 2, y: b.y + 9, width: s.width, height: s.height });
  }

  if (journal) for (const p of pages) p.drawText(journal, { x: 30, y: 10, size: 5.5, font, color: rgb(0.45, 0.45, 0.45) });

  for (const a of images.annexes ?? []) {
    const page = doc.addPage([595.28, 841.89]), img = await embed(doc, a.image), s = img.scaleToFit(500, 700);
    write(page, font, a.titre, { key: 'annexe', type: 'text', page: 0, x: 45, y: 795, w: 500, size: 10 });
    page.drawImage(img, { x: (595.28 - s.width) / 2, y: 770 - s.height, width: s.width, height: s.height });
  }
  return doc.save();
}
