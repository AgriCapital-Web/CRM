import { useEffect, useState } from "react";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Switch } from "@/components/ui/switch";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Button } from "@/components/ui/button";
import { Loader2 } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useAuth } from "@/hooks/useAuth";
import { getSafeErrorMessage } from "@/lib/safeError";

/** Bonus de référencement : pour 1 ha apporté, X % de réduction sur 1 mensualité/ha ; le pourcentage se multiplie par les hectares apportés. */
export default function ReferralBonusSettings() {
  const { toast } = useToast();
  const { user } = useAuth();
  const [actif, setActif] = useState(false);
  const [pourcentage, setPourcentage] = useState("0");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    let cancelled = false;
    void (async () => {
      const { data, error } = await (supabase as any).from("parametres_bonus_referencement").select("actif,pourcentage_par_ha").eq("id", true).maybeSingle();
      if (cancelled) return;
      if (!error && data) { setActif(Boolean(data.actif)); setPourcentage(String(data.pourcentage_par_ha ?? 0)); }
      setLoading(false);
    })();
    return () => { cancelled = true; };
  }, []);

  const save = async () => {
    const value = Number(pourcentage.replace(",", "."));
    if (!Number.isFinite(value) || value < 0 || value > 100) {
      toast({ variant: "destructive", title: "Pourcentage invalide", description: "Saisissez une valeur entre 0 et 100." });
      return;
    }
    setSaving(true);
    try {
      const { error } = await (supabase as any).from("parametres_bonus_referencement")
        .update({ actif, pourcentage_par_ha: value, updated_by: user?.id || null, updated_at: new Date().toISOString() }).eq("id", true);
      if (error) throw error;
      toast({ title: "Bonus de référencement enregistré" });
    } catch (error) {
      toast({ variant: "destructive", title: "Enregistrement impossible", description: getSafeErrorMessage(error) });
    } finally { setSaving(false); }
  };

  if (loading) return <div className="flex justify-center p-6"><Loader2 className="h-5 w-5 animate-spin" /></div>;
  return (
    <Card>
      <CardHeader className="pb-3"><CardTitle className="text-base">Bonus de référencement client</CardTitle></CardHeader>
      <CardContent className="space-y-4">
        <div className="flex items-center justify-between gap-3">
          <Label htmlFor="bonus-actif">Activer le bonus</Label>
          <Switch id="bonus-actif" checked={actif} onCheckedChange={setActif} />
        </div>
        <div className="max-w-xs space-y-1">
          <Label htmlFor="bonus-pct">Réduction sur 1 mensualité par hectare apporté (%)</Label>
          <Input id="bonus-pct" inputMode="decimal" value={pourcentage} onChange={(e) => setPourcentage(e.target.value)} disabled={!actif} />
        </div>
        <Button onClick={() => void save()} disabled={saving} className="gap-2">{saving && <Loader2 className="h-4 w-4 animate-spin" />}Enregistrer</Button>
      </CardContent>
    </Card>
  );
}
