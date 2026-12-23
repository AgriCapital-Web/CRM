import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

type CredentialRow = {
  password_ciphertext: string;
  password_iv: string;
  password_tag: string;
  credential_key_version?: number | null;
};

type EncryptedMailPassword = {
  password_ciphertext: string;
  password_iv: string;
  password_tag: string;
};

const readKey = (name: string): Buffer | null => {
  const raw = String(process.env[name] || "").trim();
  if (!raw) return null;
  const decoded = Buffer.from(raw, "base64");
  return decoded.length === 32 ? decoded : null;
};

const encryptWithKey = (password: string, key: Buffer): EncryptedMailPassword => {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  const ciphertext = Buffer.concat([cipher.update(password, "utf8"), cipher.final()]);
  return {
    password_ciphertext: ciphertext.toString("base64"),
    password_iv: iv.toString("base64"),
    password_tag: cipher.getAuthTag().toString("base64"),
  };
};

const decryptWithKey = (row: CredentialRow, key: Buffer): string => {
  const decipher = createDecipheriv("aes-256-gcm", key, Buffer.from(row.password_iv, "base64"));
  decipher.setAuthTag(Buffer.from(row.password_tag, "base64"));
  return Buffer.concat([
    decipher.update(Buffer.from(row.password_ciphertext, "base64")),
    decipher.final(),
  ]).toString("utf8");
};

export const hasLegacyMailCredentialKey = (): boolean => Boolean(readKey("MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY"));

export const encryptMailPassword = (password: string): EncryptedMailPassword => {
  const primary = readKey("MAIL_CREDENTIALS_ENCRYPTION_KEY");
  if (!primary) throw new Error("La clé principale de chiffrement Mail n'est pas configurée.");
  return encryptWithKey(password, primary);
};

/**
 * Reads old and current ciphertext without ever deleting or replacing it on failure.
 * When the legacy key opens a row, returns a fresh AES-GCM ciphertext under the
 * current key so callers can persist the migration and move the row to version 1.
 */
export const decryptMailPassword = (row: CredentialRow): {
  password: string;
  reencrypted: EncryptedMailPassword | null;
  credential_key_version: number;
} => {
  const primary = readKey("MAIL_CREDENTIALS_ENCRYPTION_KEY");
  const legacy = readKey("MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY");
  const version = Number(row.credential_key_version ?? 0);
  const candidates = version === 1 ? [primary, legacy] : [legacy, primary];
  const tried: Buffer[] = [];

  for (const candidate of candidates) {
    if (!candidate || tried.some((existing) => existing.equals(candidate))) continue;
    tried.push(candidate);
    try {
      const password = decryptWithKey(row, candidate);
      const isPrimary = Boolean(primary && candidate.equals(primary));
      const needsMigration = !isPrimary || version !== 1;
      return {
        password,
        reencrypted: needsMigration && primary ? encryptWithKey(password, primary) : null,
        credential_key_version: primary && needsMigration ? 1 : version,
      };
    } catch {
      // Continue with the other configured key. Ciphertext remains untouched.
    }
  }

  throw new Error(
    "Impossible de déchiffrer les identifiants Mail enregistrés avec la clé serveur actuellement active. Les données chiffrées sont conservées ; restaurez la clé utilisée lors de l’enregistrement avant toute nouvelle authentification.",
  );
};
