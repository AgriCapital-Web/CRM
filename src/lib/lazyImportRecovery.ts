import { APP_BUILD_VERSION } from "@/lib/appVersion";

const RECOVERY_KEY = "agricapital-lazy-import-recovery:" + APP_BUILD_VERSION;
const CHUNK_FAILURES = [
  /failed to fetch dynamically imported module/i,
  /importing a module script failed/i,
  /error loading dynamically imported module/i,
  /loading chunk [\w-]+ failed/i,
  /chunkloaderror/i,
  /unable to preload css for/i,
];

export function isLazyImportFailure(error: unknown): boolean {
  const message = error instanceof Error ? error.message : String(error ?? "");
  return CHUNK_FAILURES.some((pattern) => pattern.test(message));
}

/** Reload the current shell once after a stale hashed asset failure; preserve all app data. */
export async function recoverFromLazyImportFailure(error: unknown): Promise<boolean> {
  if (!isLazyImportFailure(error) || !navigator.onLine) return false;
  const target = new URL(window.location.href);
  if (target.searchParams.has("__agri_recovery")) return false;
  try {
    if (window.sessionStorage.getItem(RECOVERY_KEY) === "1") return false;
    window.sessionStorage.setItem(RECOVERY_KEY, "1");
  } catch { /* The URL marker remains a second guard. */ }
  try {
    const registration = await navigator.serviceWorker?.getRegistration("/");
    if (registration) {
      await Promise.race([
        registration.update(),
        new Promise<void>((resolve) => window.setTimeout(resolve, 1200)),
      ]);
    }
  } catch { /* Navigation still requests the current HTML from the network. */ }
  target.searchParams.set("__agri_recovery", APP_BUILD_VERSION);
  window.location.replace(target.toString());
  return true;
}
