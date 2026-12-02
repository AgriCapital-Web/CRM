import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { RefreshCw, ShieldCheck } from "lucide-react";
import { acceptMandatoryPwaUpdate, APP_BUILD_VERSION } from "@/lib/registerAppServiceWorker";

type UpdateDetail = { registration?: ServiceWorkerRegistration; version?: string };

export default function RequiredPwaUpdate() {
  const [detail, setDetail] = useState<UpdateDetail | null>(null);
  const [installing, setInstalling] = useState(false);

  useEffect(() => {
    if (window.location.hostname === "verify.agricapital.ci") return;
    const show = (event: Event) => setDetail((event as CustomEvent<UpdateDetail>).detail || {});
    window.addEventListener("agri:pwa-update-required", show);
    // Recover the event if registration completed before React mounted.
    // A real waiting worker is the only condition that can show this dialog.
    void navigator.serviceWorker?.getRegistration("/").then((registration) => {
      const installed = window.matchMedia("(display-mode: standalone)").matches || (navigator as any).standalone === true;
      if (installed && registration?.waiting) {
        show(new CustomEvent("agri:pwa-update-required", {
          detail: { registration, version: APP_BUILD_VERSION },
        }));
      }
    });
    return () => window.removeEventListener("agri:pwa-update-required", show);
  }, []);

  if (!detail) return null;
  const apply = async () => {
    setInstalling(true);
    try { await acceptMandatoryPwaUpdate(detail.registration); }
    catch { setInstalling(false); }
  };

  return (
    <div className="fixed inset-0 z-[10000] flex items-center justify-center bg-black/75 p-4" role="alertdialog" aria-modal="true" aria-labelledby="pwa-update-title">
      <div className="w-full max-w-md rounded-2xl bg-background p-6 shadow-2xl">
        <div className="mb-4 flex h-12 w-12 items-center justify-center rounded-full bg-primary/10 text-primary"><ShieldCheck className="h-6 w-6" /></div>
        <h2 id="pwa-update-title" className="text-xl font-bold">Mise à jour obligatoire</h2>
        <p className="mt-2 text-sm text-muted-foreground">Une nouvelle version d’AgriCapital 360 est disponible. Installez-la pour continuer à utiliser le CRM avec la version à jour.</p>
        <Button className="mt-5 w-full" onClick={apply} disabled={installing}>
          <RefreshCw className={installing ? "mr-2 h-4 w-4 animate-spin" : "mr-2 h-4 w-4"} />
          {installing ? "Installation en cours…" : "Installer la mise à jour"}
        </Button>
        <p className="mt-3 text-center text-xs text-muted-foreground">Si Android conserve l’ancienne icône, supprimez le raccourci de l’écran d’accueil puis ajoutez à nouveau AgriCapital 360 depuis le navigateur. Le site ne peut pas désinstaller ce raccourci à votre place.</p>
      </div>
    </div>
  );
}
