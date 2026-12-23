import { afterEach, describe, expect, it, vi } from "vitest";
import { decryptMailPassword, encryptMailPassword } from "../../api/mail-credentials";

const OLD_KEY = Buffer.alloc(32, 7).toString("base64");
const CURRENT_KEY = Buffer.alloc(32, 19).toString("base64");

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("Mail credential key rotation", () => {
  it("decrypts version 1 with the primary key without re-encrypting", () => {
    vi.stubEnv("MAIL_CREDENTIALS_ENCRYPTION_KEY", CURRENT_KEY);
    vi.stubEnv("MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY", OLD_KEY);
    const encrypted = encryptMailPassword("mail-password-123");
    const result = decryptMailPassword({ ...encrypted, credential_key_version: 1 });
    expect(result.password).toBe("mail-password-123");
    expect(result.reencrypted).toBeNull();
    expect(result.credential_key_version).toBe(1);
  });

  it("recovers version 0 with the legacy key and migrates it to the primary key", () => {
    vi.stubEnv("MAIL_CREDENTIALS_ENCRYPTION_KEY", OLD_KEY);
    const oldCiphertext = encryptMailPassword("legacy-mail-password");
    vi.stubEnv("MAIL_CREDENTIALS_ENCRYPTION_KEY", CURRENT_KEY);
    vi.stubEnv("MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY", OLD_KEY);

    const recovered = decryptMailPassword({ ...oldCiphertext, credential_key_version: 0 });
    expect(recovered.password).toBe("legacy-mail-password");
    expect(recovered.reencrypted).not.toBeNull();
    expect(recovered.credential_key_version).toBe(1);

    const migrated = decryptMailPassword({
      ...recovered.reencrypted!,
      credential_key_version: recovered.credential_key_version,
    });
    expect(migrated.password).toBe("legacy-mail-password");
    expect(migrated.reencrypted).toBeNull();
  });

  it("does not mutate or discard ciphertext when the legacy key is unavailable", () => {
    vi.stubEnv("MAIL_CREDENTIALS_ENCRYPTION_KEY", CURRENT_KEY);
    vi.stubEnv("MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY", "");
    const row = {
      password_ciphertext: "preserved-ciphertext",
      password_iv: "preserved-iv",
      password_tag: "preserved-tag",
      credential_key_version: 0,
    };
    expect(() => decryptMailPassword(row)).toThrow(/Impossible de déchiffrer les identifiants Mail enregistrés/i);
    expect(row).toEqual({
      password_ciphertext: "preserved-ciphertext",
      password_iv: "preserved-iv",
      password_tag: "preserved-tag",
      credential_key_version: 0,
    });
  });
});
