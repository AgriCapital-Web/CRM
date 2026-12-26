export const APP_BUILD_VERSION = "3.4.3";

export type AgriCapitalVersionBump = "major" | "minor" | "patch";

export function nextAgriCapitalVersion(version: string, bump: AgriCapitalVersionBump): string {
  const match = /^(\d)\.(\d)\.(\d)$/.exec(version);
  if (!match) throw new Error("La version doit respecter le format M.m.c avec un chiffre par segment.");

  let major = Number(match[1]);
  let minor = Number(match[2]);
  let patch = Number(match[3]);

  if (bump === "major") {
    if (major === 9) throw new Error("La version majeure maximale est atteinte.");
    major += 1;
    minor = 0;
    patch = 0;
  } else if (bump === "minor") {
    if (minor === 9) {
      if (major === 9) throw new Error("La version majeure maximale est atteinte.");
      major += 1;
      minor = 0;
    } else {
      minor += 1;
    }
    patch = 0;
  } else if (patch < 9) {
    patch += 1;
  } else {
    patch = 0;
    if (minor < 9) {
      minor += 1;
    } else {
      if (major === 9) throw new Error("La version majeure maximale est atteinte.");
      major += 1;
      minor = 0;
    }
  }

  return String(major) + "." + String(minor) + "." + String(patch);
}
