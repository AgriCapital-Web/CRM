import { describe, expect, it } from "vitest";
import { APP_BUILD_VERSION } from "@/lib/registerAppServiceWorker";

describe("version de référence AgriCapital 360", () => {
  it("conserve la version approuvée par le client", () => {
    expect(APP_BUILD_VERSION).toBe("2.3.9");
    expect(APP_BUILD_VERSION).not.toBe("2.3.10");
  });
});
