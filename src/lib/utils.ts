import { clsx, type ClassValue } from "clsx";
import { twMerge } from "tailwind-merge";

export function normalizeSearchText(value?: unknown): string {
  return String(value ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase("fr-FR").trim();
}

export function matchesAccentInsensitive(value: unknown, query: unknown): boolean {
  const needle = normalizeSearchText(query);
  return !needle || normalizeSearchText(value).includes(needle);
}

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}

const displayCaseName = (value: string) => {
  const lower = value.trim().toLocaleLowerCase("fr-FR");
  return lower.replace(/(^|[\s’'-])(\p{L})/gu, (_match, boundary, letter) => boundary + letter.toLocaleUpperCase("fr-FR"));
};

const uppercaseName = (value: string) => value.trim().toLocaleUpperCase("fr-FR");

/** Règle unique AgriCapital : dernier prénom usuel, puis NOM en majuscules. */
export function formatStructuredPersonName(lastName?: string | null, givenNames?: string | null): string {
  const surname = String(lastName || "").trim().replace(/\s+/g, " ");
  const given = String(givenNames || "").trim().split(/\s+/).filter(Boolean).pop() || "";
  if (!surname && !given) return "Utilisateur";
  if (!surname) return displayCaseName(given);
  if (!given) return uppercaseName(surname);
  return displayCaseName(given) + " " + uppercaseName(surname);
}

/** Repli pour les anciens profils enregistrés sous la forme NOM + prénoms. */
export function formatUserShortName(fullName?: string | null): string {
  const parts = String(fullName || "").trim().split(/\s+/).filter(Boolean);
  if (!parts.length) return "Utilisateur";
  if (parts.length === 1) return uppercaseName(parts[0]);
  const first = parts[0];
  const last = parts[parts.length - 1];
  const firstIsUpper = first === first.toLocaleUpperCase("fr-FR") && first !== first.toLocaleLowerCase("fr-FR");
  const lastIsUpper = last === last.toLocaleUpperCase("fr-FR") && last !== last.toLocaleLowerCase("fr-FR");
  // Les profils récents stockent déjà PRENOMS NOM ; les anciens profils sans champs
  // structurés restent souvent au format NOM PRENOMS.
  if (!firstIsUpper && lastIsUpper) {
    return displayCaseName(parts[parts.length - 2]) + " " + uppercaseName(last);
  }
  return formatStructuredPersonName(first, parts.slice(1).join(" "));
}

/** Nom de communication. Les champs structurés priment toujours sur le nom complet historique. */
export function formatRecipientName(
  fullName?: string | null,
  sourceType?: string | null,
  lastName?: string | null,
  givenNames?: string | null,
): string {
  if (String(lastName || "").trim() || String(givenNames || "").trim()) {
    return formatStructuredPersonName(lastName, givenNames);
  }
  const parts = String(fullName || "").trim().split(/\s+/).filter(Boolean);
  if (!parts.length) return "Contact";
  if (parts.length === 1) return uppercaseName(parts[0]);
  // Leads/prospects sont historiquement stockés PRENOMS NOM ; les fiches clients/utilisateurs
  // historiques sont souvent NOM PRENOMS. Sans champs structurés, on applique leur convention.
  if (sourceType === "lead" || sourceType === "prospect") {
    return formatStructuredPersonName(parts[parts.length - 1], parts.slice(0, -1).join(" "));
  }
  const first = parts[0];
  const last = parts[parts.length - 1];
  const firstIsUpper = first === first.toLocaleUpperCase("fr-FR") && first !== first.toLocaleLowerCase("fr-FR");
  const lastIsUpper = last === last.toLocaleUpperCase("fr-FR") && last !== last.toLocaleLowerCase("fr-FR");
  if (!firstIsUpper && lastIsUpper) {
    return formatStructuredPersonName(last, parts[parts.length - 2]);
  }
  return formatStructuredPersonName(first, parts.slice(1).join(" "));
}

/** Affichage en tableau : tous les prénoms et le nom de famille, intégralement en majuscules. */
export function formatStructuredTablePersonName(lastName?: string | null, givenNames?: string | null, fullName?: string | null): string {
  const surname = String(lastName || "").trim().replace(/\s+/g, " ");
  const given = String(givenNames || "").trim().replace(/\s+/g, " ");
  const structuredName = [given, surname].filter(Boolean).join(" ");
  if (surname && given) return uppercaseName(structuredName);
  return formatTablePersonName(fullName || structuredName);
}

/** Les noms complets historiques sont déjà enregistrés dans l'ordre d'affichage ; les tableaux les gardent tous et les passent en majuscules. */
export function formatTablePersonName(fullName?: string | null): string {
  const value = String(fullName || "").trim().replace(/\s+/g, " ");
  return value ? uppercaseName(value) : "—";
}

/** Version tableau pour les contacts avec champs structurés ou nom complet historique. */
export function formatTableRecipientName(
  fullName?: string | null,
  _sourceType?: string | null,
  lastName?: string | null,
  givenNames?: string | null,
): string {
  if (String(lastName || "").trim() || String(givenNames || "").trim()) {
    return formatStructuredTablePersonName(lastName, givenNames, fullName);
  }
  return formatTablePersonName(fullName);
}

/** Même règle pour les bandeaux et messages à partir des anciens profils NOM + prénoms. */
export function formatWelcomeName(fullName?: string | null): string {
  return formatUserShortName(fullName);
}

export function formatUserProfileName(fullName?: string | null): string {
  return formatUserShortName(fullName);
}


type NormalizableTextField = HTMLInputElement | HTMLTextAreaElement;
type CrmTextNormalizationMode = "none" | "uppercase" | "sentence";

const stripTextAccents = (value: string): string =>
  value.normalize("NFD").replace(/[\u0300-\u036f]/g, "");

const getTextFieldContext = (field: NormalizableTextField): string => {
  const labels = field.labels ? Array.from(field.labels).map(label => label.textContent || "").join(" ") : "";
  return stripTextAccents([
    field.name,
    field.id,
    field.getAttribute("aria-label"),
    field.getAttribute("placeholder"),
    field.getAttribute("data-field"),
    labels,
  ].filter(Boolean).join(" ").replace(/([a-z])([A-Z])/g, "$1 $2")).toLocaleLowerCase("fr-FR");
};

const getCrmTextNormalizationMode = (field: NormalizableTextField): CrmTextNormalizationMode => {
  const context = getTextFieldContext(field);
  const type = field instanceof HTMLInputElement ? field.type.toLowerCase() : "textarea";

  if (field instanceof HTMLInputElement && [
    "email", "password", "tel", "number", "url", "search", "date", "datetime-local",
    "month", "week", "time", "color", "file", "range", "checkbox", "radio", "hidden",
  ].includes(type)) return "none";

  if (/(^|[^a-z])(email|e-mail|telephone|phone|whatsapp|password|otp|pin|code|identifiant|username|login|url|lien|slug|token|matricule|reference|iban|compte bancaire|numero de compte)([^a-z]|$)/i.test(context)) {
    return "none";
  }

  if (/(^|[^a-z])(nom|prenom|noms|prenoms|name|first name|last name|firstname|lastname|given name|family name|surname|sur name|full name|nom complet|nom de famille|raison sociale|entreprise|societe)([^a-z]|$)/i.test(context)) {
    return "uppercase";
  }

  if (/(^|[^a-z])(localite|village|residence|lieu|localisation|locality|location|ville|commune|quartier|pays|region|departement|province|zone|adresse|address|site)([^a-z]|$)/i.test(context)) {
    return "uppercase";
  }

  return "sentence";
};

const normalizeCrmTextValue = (value: string, mode: CrmTextNormalizationMode): string => {
  if (mode === "none") return value;
  const text = stripTextAccents(value);
  if (mode === "uppercase") return text.toLocaleUpperCase("fr-FR");
  return text.replace(/\p{L}/u, letter => letter.toLocaleUpperCase("fr-FR"));
};

/** Normalise une valeur de champ selon sa nature (identité, localité ou texte courant). */
export function normalizeCrmTextField(field: NormalizableTextField): string {
  return normalizeCrmTextValue(field.value, getCrmTextNormalizationMode(field));
}

/** Installe une normalisation à la capture pour couvrir les formulaires de toutes les pages. */
export function installGlobalTextNormalization(): void {
  if (typeof document === "undefined" || document.documentElement.dataset.crmTextNormalization === "active") return;
  document.documentElement.dataset.crmTextNormalization = "active";

  const normalizeEventTarget = (event: Event) => {
    if (event.type === "input" && (event as InputEvent).isComposing) return;
    const field = event.target;
    if (!(field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement)) return;

    const mode = getCrmTextNormalizationMode(field);
    if (mode === "none") return;

    const before = field.value;
    const after = normalizeCrmTextValue(before, mode);
    if (before === after) return;

    const start = field.selectionStart;
    const end = field.selectionEnd;
    const nextStart = start === null ? null : normalizeCrmTextValue(before.slice(0, start), mode).length;
    const nextEnd = end === null ? null : normalizeCrmTextValue(before.slice(0, end), mode).length;

    const valueSetter = Object.getOwnPropertyDescriptor(
      field instanceof HTMLInputElement ? HTMLInputElement.prototype : HTMLTextAreaElement.prototype,
      "value",
    )?.set;
    if (valueSetter) valueSetter.call(field, after);
    else field.value = after;
    if (nextStart !== null && nextEnd !== null) {
      try { field.setSelectionRange(Math.min(nextStart, after.length), Math.min(nextEnd, after.length)); }
      catch { /* Certains champs ne prennent pas en charge la sélection du curseur. */ }
    }
  };

  document.addEventListener("input", normalizeEventTarget, true);
  document.addEventListener("change", normalizeEventTarget, true);
  document.addEventListener("compositionend", normalizeEventTarget, true);
  document.addEventListener("blur", normalizeEventTarget, true);
}

/** Nom d’expéditeur compact : dernier prénom suivi de l’initiale du nom. */
export function formatSenderShortName(fullName?: string | null, lastName?: string | null, givenNames?: string | null): string {
  const surnameParts = String(lastName || "").trim().split(/\s+/).filter(Boolean);
  const givenParts = String(givenNames || "").trim().split(/\s+/).filter(Boolean);
  const parts = String(fullName || "").trim().split(/\s+/).filter(Boolean);
  const surname = surnameParts[surnameParts.length - 1] || parts[parts.length - 1] || "";
  const given = givenParts[givenParts.length - 1] || parts[parts.length - 2] || "";
  if (!surname && !given) return "Utilisateur";
  if (!given) return uppercaseName(surname);
  return displayCaseName(given) + " " + uppercaseName(surname.charAt(0)) + ".";
}
