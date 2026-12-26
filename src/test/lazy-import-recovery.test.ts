import { describe, expect, it } from "vitest";
import { isLazyImportFailure } from "@/lib/lazyImportRecovery";

describe("récupération des imports différés", () => {
  it("reconnaît l’échec Vite d’un module dynamique", () => {
    expect(isLazyImportFailure(new Error("Failed to fetch dynamically imported module: /assets/PlantationsMap.js"))).toBe(true);
  });

  it("reconnaît les erreurs de chunks et de préchargement CSS", () => {
    expect(isLazyImportFailure(new Error("Loading chunk 42 failed"))).toBe(true);
    expect(isLazyImportFailure(new Error("Unable to preload CSS for /assets/page.css"))).toBe(true);
  });

  it("ne traite pas les erreurs métier comme des échecs de chunk", () => {
    expect(isLazyImportFailure(new Error("Permission denied"))).toBe(false);
  });
});
