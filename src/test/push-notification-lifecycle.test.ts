import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const readRootFile = (filePath: string) =>
  readFileSync(new URL("../../" + filePath, import.meta.url), "utf8");
const pushHook = readRootFile("src/hooks/usePushNotifications.tsx");

describe("cycle des notifications Push", () => {
  it("ne tente pas de créer un abonnement automatiquement au démarrage", () => {
    expect(pushHook).not.toContain("autoEnableAttempted");
    expect(pushHook).not.toContain("void enablePush();");
  });

  it("ne contient plus l'ancien nom ni l'alerte répétitive d'activation", () => {
    expect(pushHook).not.toContain("AC_Teams");
    expect(pushHook).not.toContain("Activation impossible");
    expect(pushHook).not.toContain("Le service de notifications du navigateur ne répond pas");
  });
});
