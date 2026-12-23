import { describe, expect, it } from "vitest";
import { APP_BUILD_VERSION } from "@/lib/registerAppServiceWorker";
import { nextAgriCapitalVersion } from "@/lib/appVersion";

describe("versionnement AgriCapital 360", () => {
  it("utilise trois segments décimaux compris chacun entre 0 et 9", () => {
    expect(APP_BUILD_VERSION).toMatch(/^\d\.\d\.\d$/);
  });

  it("applique le report du correctif vers le segment mineur", () => {
    expect(nextAgriCapitalVersion("2.3.8", "patch")).toBe("2.3.9");
    expect(nextAgriCapitalVersion("2.3.9", "patch")).toBe("2.4.0");
    expect(nextAgriCapitalVersion("3.1.9", "minor")).toBe("3.2.0");
    expect(nextAgriCapitalVersion("3.3.2", "patch")).toBe("3.3.3");
    expect(APP_BUILD_VERSION).toBe("3.3.3");
  });

  it("applique le report du segment mineur vers le majeur", () => {
    expect(nextAgriCapitalVersion("2.9.9", "patch")).toBe("3.0.0");
    expect(nextAgriCapitalVersion("2.8.9", "minor")).toBe("2.9.0");
  });

  it("refuse les formats à plusieurs chiffres ou les dépassements", () => {
    expect(() => nextAgriCapitalVersion("2.3.10", "patch")).toThrow();
    expect(() => nextAgriCapitalVersion("9.9.9", "patch")).toThrow();
  });
});
