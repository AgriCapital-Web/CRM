import { useCallback, useEffect, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Badge } from "@/components/ui/badge";
import { ShieldCheck, Search } from "lucide-react";

type Verification = { valid: boolean; reference?: string; contract_type?: string; approved_at?: string; document_sha256?: string | null; document_finalized_at?: string | null };

export default function ContractVerification() {
  const [params] = useSearchParams();
  const [code, setCode] = useState(params.get("code") || "");
  const [result, setResult] = useState<Verification | null>(null);
  const [loading, setLoading] = useState(false);
  const verify = useCallback(async (value: string) => {
    if (!value.trim()) return;
    setLoading(true);
    setResult(null);
    try {
      const { data, error } = await supabase.functions.invoke("contract-workflow", { body: { action: "verify", verification_code: value.trim() } });
      if (error) throw error;
      setResult(data as Verification);
    } catch {
      setResult({ valid: false });
    } finally { setLoading(false); }
  }, []);
  const initialCode = params.get("code") || "";
  useEffect(() => { if (initialCode) void verify(initialCode); }, [initialCode, verify]);
  return <main className="flex min-h-screen items-center justify-center bg-muted/30 p-4">
    <Card className="w-full max-w-lg">
      <CardHeader><CardTitle className="flex items-center gap-2"><ShieldCheck className="h-5 w-5"/>Vérification d’un document AgriCapital</CardTitle></CardHeader>
      <CardContent className="space-y-4">
        <form className="flex gap-2" onSubmit={event => { event.preventDefault(); void verify(code); }}><Input value={code} onChange={event => setCode(event.target.value)} placeholder="Code de vérification"/><Button disabled={loading || !code.trim()}><Search className="mr-2 h-4 w-4"/>Vérifier</Button></form>
        {result && (result.valid ? <div className="space-y-2 rounded-lg border p-4"><Badge>Document approuvé</Badge><p className="font-semibold">{result.reference}</p><p className="text-sm text-muted-foreground">{result.contract_type?.replace(/_/g, " ")}</p><p className="text-xs text-muted-foreground">Validation le {result.approved_at ? new Date(result.approved_at).toLocaleString("fr-FR") : "—"}</p><p className="text-xs text-muted-foreground">Document finalisé le {result.document_finalized_at ? new Date(result.document_finalized_at).toLocaleString("fr-FR") : "—"}</p><div className="rounded-md bg-muted/50 p-2"><p className="text-xs font-medium">Empreinte SHA-256</p><p className="mt-1 break-all font-mono text-[10px]">{result.document_sha256 || "Non disponible pour ce document."}</p></div></div> : <div className="rounded-lg border border-destructive/40 p-4 text-sm text-destructive">Code inconnu, document non approuvé ou document non vérifiable.</div>)}
      </CardContent>
    </Card>
  </main>;
}
