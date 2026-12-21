import { describe, expect, it } from "vitest";
import { APP_BUILD_VERSION } from "@/lib/registerAppServiceWorker";

describe("versionnement AgriCapital 360", () => {
  it("utilise trois segments décimaux compris chacun entre 0 et 9", () => {
    expect(APP_BUILD_VERSION).toMatch(/^\\d\\.\\d\\.\\d$/);
  });

  it("ne fige pas la version courante et autorise la progression après 2.3.9", () => {
    // La valeur courante évolue selon la livraison ; la règle de report est documentée dans AGENTS.md.
    expect(APP_BUILD_VERSION).not.toBe("2.3.10");
  });
});
