import { APP_BUILD_VERSION } from "@/lib/appVersion";
export { APP_BUILD_VERSION };

const PREVIEW_HOSTS = ["lovableproject.com", "lovableproject-dev.com", "beta.lovable.dev"];

function registrationAllowed() {
  const host = window.location.hostname;
  if (host === "verify.agricapital.ci") return false;
  const previewHost = host.startsWith("id-preview--") || host.startsWith("preview--") ||
    PREVIEW_HOSTS.some((root) => host === root || host.endsWith("." + root));
  return import.meta.env.PROD && window.top === window.self && !previewHost &&
    new URLSearchParams(location.search).get("sw") !== "off";
}

async function unregisterAppWorkers() {
  const registrations = await navigator.serviceWorker.getRegistrations();
  await Promise.all(registrations.filter((registration) =>
    registration.active?.scriptURL.endsWith("/sw.js")
  ).map((registration) => registration.unregister()));
}

export async function registerAppServiceWorker() {
  if (!("serviceWorker" in navigator)) return;
  if (!registrationAllowed()) {
    await unregisterAppWorkers();
    return;
  }
  let refreshing = false;
  const reloadOnce = () => {
    if (refreshing) return;
    refreshing = true;
    window.location.reload();
  };
  try {
    const registration = await navigator.serviceWorker.register("/sw.js", { scope: "/", updateViaCache: "none" });
    navigator.serviceWorker.addEventListener("controllerchange", () => {
      if (navigator.serviceWorker.controller) reloadOnce();
    });
    const activateWhenReady = (worker: ServiceWorker | null) => {
      if (!worker) return;
      const activate = () => {
        if (worker.state === "installed" && navigator.serviceWorker.controller) {
          worker.postMessage({ type: "SKIP_WAITING" });
        }
      };
      worker.addEventListener("statechange", activate);
      activate();
    };
    registration.addEventListener("updatefound", () => activateWhenReady(registration.installing));
    if (registration.waiting && navigator.serviceWorker.controller) {
      registration.waiting.postMessage({ type: "SKIP_WAITING" });
    }
    const checkForUpdate = () => {
      if (document.visibilityState === "visible") void registration.update().catch(() => undefined);
    };
    checkForUpdate();
    document.addEventListener("visibilitychange", checkForUpdate);
  } catch {
    // Les erreurs temporaires ne bloquent jamais l'ouverture du CRM.
  }
}

// Compatibilité de compilation pour l'ancien composant non monté dans l'application.
export async function acceptMandatoryPwaUpdate(registration?: ServiceWorkerRegistration) {
  const target = registration || await navigator.serviceWorker.getRegistration("/");
  target?.waiting?.postMessage({ type: "SKIP_WAITING" });
}
