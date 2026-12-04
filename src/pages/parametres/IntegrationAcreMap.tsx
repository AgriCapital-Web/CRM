import { useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { ArrowRight, CheckCircle2, Layers3, MapPinned, Ruler, Scissors } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";

type AcreMapStats = { parcels: number; measurements: number; plans: number; lots: number };
const emptyStats: AcreMapStats = { parcels: 0, measurements: 0, plans: 0, lots: 0 };

export default function IntegrationAcreMap() {
  const navigate = useNavigate();
  const [stats, setStats] = useState<AcreMapStats>(emptyStats);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);

  useEffect(() => {
    let active = true;
    const load = async () => {
      setLoading(true);
      const db = supabase as any;
      const [parcels, measurements, plans, lots] = await Promise.all([
        db.from("parcelles").select("id", { count: "exact", head: true }),
        db.from("acremap_measurements").select("id", { count: "exact", head: true }),
        db.from("acremap_morcellement_plans").select("id", { count: "exact", head: true }),
        db.from("lots_hectares").select("id", { count: "exact", head: true }),
      ]);
      if (!active) return;
      const failed = [parcels, measurements, plans, lots].some((result) => result.error);
      setError(failed);
      if (!failed) setStats({
        parcels: parcels.count || 0,
        measurements: measurements.count || 0,
        plans: plans.count || 0,
        lots: lots.count || 0,
      });
      setLoading(false);
    };
    void load();
    return () => { active = false; };
  }, []);

  const metrics = [
    { label: "Parcelles", value: stats.parcels, icon: MapPinned },
    { label: "Levés GPS", value: stats.measurements, icon: Ruler },
    { label: "Plans de morcellement", value: stats.plans, icon: Scissors },
    { label: "Lots", value: stats.lots, icon: Layers3 },
  ];

  return (
    <div className="space-y-4">
      <Card>
        <CardHeader className="gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div className="space-y-1">
            <div className="flex items-center gap-2">
              <MapPinned className="h-5 w-5 text-primary" />
              <CardTitle>AcreMap</CardTitle>
              <Badge variant="secondary" className="gap-1"><CheckCircle2 className="h-3 w-3" />Module intégré</Badge>
            </div>
            <CardDescription>Les levés GPS, mesures, plans et lots utilisent désormais la base de données AgriCapital 360.</CardDescription>
          </div>
          <Button onClick={() => navigate("/acremap")} className="shrink-0">
            Ouvrir AcreMap <ArrowRight className="ml-2 h-4 w-4" />
          </Button>
        </CardHeader>
        <CardContent className="space-y-3">
          {error && <p className="text-sm text-destructive">Les statistiques AcreMap ne sont pas accessibles avec les droits actuels.</p>}
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
            {metrics.map(({ label, value, icon: Icon }) => (
              <div key={label} className="rounded-lg border bg-muted/20 p-3">
                <div className="mb-2 flex items-center gap-2 text-muted-foreground"><Icon className="h-4 w-4" /><span className="text-xs">{label}</span></div>
                <p className="text-xl font-bold tabular-nums">{loading ? "—" : value.toLocaleString("fr-FR")}</p>
              </div>
            ))}
          </div>
        </CardContent>
      </Card>
    </div>
  );
}
