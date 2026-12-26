import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { APP_BUILD_VERSION, nextAgriCapitalVersion } from "@/lib/appVersion";

const readRootFile = (path: string) => readFileSync(new URL("../../" + path, import.meta.url), "utf8");

describe("versionnement AgriCapital 360", () => {
  it("utilise trois segments décimaux compris chacun entre 0 et 9", () => {
    expect(APP_BUILD_VERSION).toMatch(/^\d\.\d\.\d$/);
  });

  it("synchronise toutes les références actives de la version publiée", () => {
    const packageJson = JSON.parse(readRootFile("package.json"));
    const packageLock = JSON.parse(readRootFile("package-lock.json"));
    const manifest = JSON.parse(readRootFile("public/manifest-crm.json"));
    const indexHtml = readRootFile("index.html");
    const serviceWorker = readRootFile("public/sw.js");
    const readme = readRootFile("README.md");
    const changelog = readRootFile("CHANGELOG.md");
    const roadmap = readRootFile("roadmap.md");
    const manifestUrl = indexHtml.match(/manifest-crm\.json\?v=([^"\s]+)/)?.[1];

    expect(packageJson.version).toBe(APP_BUILD_VERSION);
    expect(packageLock.version).toBe(APP_BUILD_VERSION);
    expect(packageLock.packages[""].version).toBe(APP_BUILD_VERSION);
    expect(manifest.version).toBe(APP_BUILD_VERSION);
    expect(manifest.id).toBe("/");
    expect(manifestUrl).toMatch(/^\d{8}-v\d+$/);
    expect(manifestUrl?.endsWith("v" + APP_BUILD_VERSION.replaceAll(".", ""))).toBe(true);
    expect(serviceWorker).toContain("/manifest-crm.json?v=" + manifestUrl);
    expect(serviceWorker).toMatch(/const CACHE_NAME = "agricapital-crm-v\d+"/);
    expect(serviceWorker).toContain("agricapital-crm-v108");
    expect(readme).toContain("**Version de l’application :** " + APP_BUILD_VERSION);
    expect(changelog).toMatch(new RegExp("^## " + APP_BUILD_VERSION.replaceAll(".", "\\.") + " —", "m"));
    expect(roadmap).toMatch(new RegExp("^# Livraison " + APP_BUILD_VERSION.replaceAll(".", "\\.") + " —", "m"));
  });

  it("applique le report du correctif vers le segment mineur", () => {
    expect(nextAgriCapitalVersion("2.3.8", "patch")).toBe("2.3.9");
    expect(nextAgriCapitalVersion("2.3.9", "patch")).toBe("2.4.0");
    expect(nextAgriCapitalVersion("3.1.9", "minor")).toBe("3.2.0");
    expect(nextAgriCapitalVersion("3.2.2", "patch")).toBe("3.2.3");
    expect(nextAgriCapitalVersion("3.2.8", "patch")).toBe("3.2.9");
    expect(nextAgriCapitalVersion("3.3.2", "patch")).toBe("3.3.3");
    expect(nextAgriCapitalVersion("3.3.4", "patch")).toBe("3.3.5");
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
