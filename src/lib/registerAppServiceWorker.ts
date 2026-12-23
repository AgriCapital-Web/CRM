import { APP_BUILD_VERSION } from "@/lib/appVersion";
export { APP_BUILD_VERSION };

const PREVIEW_HOSTS = ["lovableproject.com", "lovableproject-dev.com", "beta.lovable.dev"];
const WORKER_RELOAD_KEY = "agricapital:worker-reload-version";
const ACCEPTED_VERSION_KEY = "agricapital-crm-update-accepted";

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

function isInstalledPwa() {
  return window.matchMedia("(display-mode: standalone)").matches || (navigator as any).standalone === true;
}

function requestMandatoryUpdate(registration?: ServiceWorkerRegistration) {
  window.dispatchEvent(new CustomEvent("agri:pwa-update-required", {
    detail: { registration, version: APP_BUILD_VERSION },
  }));
}

export async function registerAppServiceWorker() {
  if (!("serviceWorker" in navigator)) return;
  if (!registrationAllowed()) {
    await unregisterAppWorkers();
    return;
  }

  try {
    const registration = await navigator.serviceWorker.register("/sw.js", {
      scope: "/", updateViaCache: "none",
    });

    navigator.serviceWorker.addEventListener("controllerchange", () => {
      try {
        if (sessionStorage.getItem(WORKER_RELOAD_KEY) === APP_BUILD_VERSION) return;
        sessionStorage.setItem(WORKER_RELOAD_KEY, APP_BUILD_VERSION);
      } catch { /* La session peut être indisponible en navigation privée. */ }
      window.location.reload();
    });

    const activateWaitingWorker = () => {
      if (!registration.waiting || !navigator.serviceWorker.controller) return;
      if (isInstalledPwa()) requestMandatoryUpdate(registration);
      else registration.waiting.postMessage({ type: "SKIP_WAITING" });
    };
    const notifyWaiting = () => activateWaitingWorker();
    registration.addEventListener("updatefound", () => {
      const installing = registration.installing;
      if (!installing) return;
      installing.addEventListener("statechange", () => {
        if (installing.state !== "installed" || !navigator.serviceWorker.controller) return;
        if (isInstalledPwa()) requestMandatoryUpdate(registration);
        else installing.postMessage({ type: "SKIP_WAITING" });
      });
    });
    notifyWaiting();

    let updateCheck: Promise<void> | null = null;
    let lastCheckAt = 0;
    const check = () => {
      if (updateCheck || Date.now() - lastCheckAt < 5 * 60 * 1000) return updateCheck || Promise.resolve();
      lastCheckAt = Date.now();
      updateCheck = registration.update().then(notifyWaiting).catch(() => undefined).finally(() => { updateCheck = null; });
      return updateCheck;
    };
    void check();
    window.addEventListener("online", () => void check());
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "visible") void check();
    });
    window.setInterval(() => void check(), 30 * 60 * 1000);
  } catch {
    // Les erreurs temporaires de service worker ne bloquent pas le CRM.
  }
}

export async function acceptMandatoryPwaUpdate(registration?: ServiceWorkerRegistration) {
  const target = registration || await navigator.serviceWorker.getRegistration("/");
  if (!target) { window.location.reload(); return; }
  try { await target.update(); } catch { /* Un worker déjà téléchargé peut encore être activé hors ligne. */ }
  let waiting = target.waiting;
  if (!waiting && target.installing) {
    await new Promise<void>((resolve) => {
      const installing = target.installing;
      if (!installing) return resolve();
      const finish = () => {
        if (["installed", "activated", "redundant"].includes(installing.state)) {
          installing.removeEventListener("statechange", finish);
          resolve();
        }
      };
      installing.addEventListener("statechange", finish);
      window.setTimeout(resolve, 20000);
    });
    waiting = target.waiting;
  }
  window.localStorage.setItem(ACCEPTED_VERSION_KEY, APP_BUILD_VERSION);
  if (waiting) { waiting.postMessage({ type: "SKIP_WAITING" }); return; }
  // Aucun nouveau worker n’est en attente : recharger la version publiée sans effacer les données locales.
  window.location.reload();
}
