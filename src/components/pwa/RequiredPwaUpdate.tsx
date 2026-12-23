import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { RefreshCw } from "lucide-react";
import { acceptMandatoryPwaUpdate, APP_BUILD_VERSION } from "@/lib/registerAppServiceWorker";
import { unlockIncomingCallRingtone } from "@/lib/notificationFeedback";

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
    unlockIncomingCallRingtone();
    setInstalling(true);
    try { await acceptMandatoryPwaUpdate(detail.registration); }
    catch { setInstalling(false); }
  };

  return (
    <div className="fixed inset-0 z-[10000] flex items-center justify-center bg-black/75 p-4" role="alertdialog" aria-modal="true" aria-label="Mise à jour">
      <div className="w-full max-w-sm rounded-2xl bg-background p-5 shadow-2xl">
        <Button className="w-full" onClick={apply} disabled={installing} aria-label="Mettre à jour AgriCapital 360">
          <RefreshCw className={installing ? "mr-2 h-4 w-4 animate-spin" : "mr-2 h-4 w-4"} />
          {installing ? "Mise à jour…" : `Mettre à jour – V ${detail.version || APP_BUILD_VERSION}`}
        </Button>
      </div>
    </div>
  );
}
