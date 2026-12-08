import { createRoot } from "react-dom/client";
import { HelmetProvider } from "react-helmet-async";
import App from "./App.tsx";
import { AppErrorBoundary } from "./components/common/AppErrorBoundary";
import "./index.css";
import { APP_BUILD_VERSION, registerAppServiceWorker } from "./lib/registerAppServiceWorker";
import { toast as sonnerToast } from "sonner";
import { toUserText } from "./lib/userMessage";
import { installGlobalTextNormalization } from "./lib/utils";
for (const k of ["error", "warning", "info", "success", "message"] as const) {
  const orig = (sonnerToast as any)[k];
  (sonnerToast as any)[k] = (msg: unknown, opts?: any) =>
    orig(toUserText(msg), opts ? { ...opts, description: toUserText(opts.description) } : opts);
}

installGlobalTextNormalization();

// Une page restée ouverte pendant un déploiement peut encore demander un ancien
// chunk Vite supprimé. Recharger une seule fois permet de récupérer le manifeste courant.
const CHUNK_RELOAD_KEY = `agricapital:chunk-reload:${APP_BUILD_VERSION}`;
let chunkReloadAttempted = false;
window.addEventListener("vite:preloadError", (event) => {
  event.preventDefault();
  if (chunkReloadAttempted) return;
  chunkReloadAttempted = true;
  try {
    if (sessionStorage.getItem(CHUNK_RELOAD_KEY) === APP_BUILD_VERSION) return;
    sessionStorage.setItem(CHUNK_RELOAD_KEY, APP_BUILD_VERSION);
  } catch {
    // Le verrou en mémoire empêche aussi une boucle si le stockage est bloqué.
  }
  window.location.reload();
});

if (window.location.hostname.toLowerCase() !== "verify.agricapital.ci") {
  void registerAppServiceWorker();
}

createRoot(document.getElementById("root")!).render(
  <HelmetProvider>
    <AppErrorBoundary>
      <App />
    </AppErrorBoundary>
  </HelmetProvider>
);