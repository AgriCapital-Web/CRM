import { useState, type FormEvent } from "react";
import { useSearchParams } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import { ShieldCheck, LockKeyhole, RefreshCw } from "lucide-react";

export default function DocumentShare() {
  const [params] = useSearchParams();
  const token = params.get("token") || "";
  const [email, setEmail] = useState("");
  const [otp, setOtp] = useState("");
  const [url, setUrl] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");

  const verify = async (event: FormEvent) => {
    event.preventDefault();
    if (!token || !email.trim() || !/^\\d{6}$/.test(otp.trim())) {
      setError("Saisissez l'adresse e-mail autorisée et le code à 6 chiffres.");
      return;
    }
    setLoading(true);
    setError("");
    setUrl("");
    try {
      const { data, error: invokeError } = await supabase.functions.invoke("contract-workflow", {
        body: { action: "public_share", token, email: email.trim(), otp: otp.trim() },
      });
      if (invokeError) throw invokeError;
      if (data?.error) throw new Error(data.error);
      if (!data?.url) throw new Error("Document temporairement indisponible.");
      setUrl(data.url);
    } catch (reason: any) {
      setError(reason?.message || "Accès refusé. Vérifiez le lien, l'adresse e-mail et le code.");
    } finally { setLoading(false); }
  };

  return <main className="min-h-screen bg-muted/30 p-3 sm:p-6">
    <div className="mx-auto w-full max-w-5xl space-y-4">
      <Card className="mx-auto max-w-xl">
        <CardHeader><CardTitle className="flex items-center gap-2"><ShieldCheck className="h-5 w-5"/>Partage sécurisé AgriCapital</CardTitle></CardHeader>
        <CardContent className="space-y-3">
          {!token ? <p className="text-sm text-destructive">Lien de partage invalide ou incomplet.</p> : <form onSubmit={verify} className="space-y-3">
            <div className="space-y-1"><Label>Adresse e-mail autorisée</Label><Input type="email" autoComplete="email" required value={email} onChange={event => setEmail(event.target.value)} placeholder="destinataire@exemple.ci"/></div>
            <div className="space-y-1"><Label>Code OTP à 6 chiffres</Label><Input inputMode="numeric" autoComplete="one-time-code" maxLength={6} required value={otp} onChange={event => setOtp(event.target.value.replace(/\\D/g, "").slice(0, 6))} placeholder="000000"/></div>
            <Button className="w-full" disabled={loading || otp.length !== 6}><LockKeyhole className="mr-2 h-4 w-4"/>{loading ? "Vérification…" : "Vérifier et ouvrir le document"}</Button>
          </form>}
          {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
          <p className="text-xs text-muted-foreground">Le lien et le code sont contrôlés séparément. Les tentatives et ouvertures sont journalisées. L'accès au fichier est temporaire.</p>
        </CardContent>
      </Card>
      {url && <Card>
        <CardHeader><div className="flex flex-wrap items-center justify-between gap-2"><CardTitle className="text-base">Document partagé</CardTitle><Badge><ShieldCheck className="mr-1 h-3 w-3"/>Accès vérifié</Badge></div></CardHeader>
        <CardContent>
          <div className="relative overflow-hidden rounded-lg border bg-background">
            <iframe src={url} title="Document partagé AgriCapital" className="h-[78dvh] w-full border-0"/>
            <div aria-hidden="true" className="pointer-events-none absolute inset-0 grid place-items-center overflow-hidden opacity-[0.12]">
              <span className="rotate-[-28deg] whitespace-nowrap text-2xl font-bold tracking-widest text-primary sm:text-4xl">AGRiCAPITAL · DOCUMENT PARTAGÉ · {email.toLocaleUpperCase("fr-FR")}</span>
            </div>
          </div>
          <div className="mt-3 flex flex-wrap justify-end gap-2"><Button variant="outline" onClick={() => { setUrl(""); setOtp(""); }}><RefreshCw className="mr-2 h-4 w-4"/>Fermer l'aperçu</Button></div>
        </CardContent>
      </Card>}
    </div>
  </main>;
}
