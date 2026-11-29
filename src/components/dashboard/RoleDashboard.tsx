import { useState, useEffect } from "react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { MetricProgressList } from "@/components/common/MetricProgressList";
import { Badge } from "@/components/ui/badge";
import { Users, Sprout, CreditCard, TrendingUp, MapPin, Target, Wrench, DollarSign } from "lucide-react";

interface ZoneStats {
  totalClients: number;
  totalPlantations: number;
  totalHectares: number;
  totalPaiements: number;
  paiementsEnAttente: number;
  plantationsEnProduction: number;
  equipes: number;
  zoneName: string;
}

export const RoleDashboard = () => {
  const { user } = useAuth();
  const { can, capabilities } = usePermissions();
  const [stats, setStats] = useState<ZoneStats>({
    totalClients: 0, totalPlantations: 0, totalHectares: 0,
    totalPaiements: 0, paiementsEnAttente: 0, plantationsEnProduction: 0,
    equipes: 0, zoneName: "",
  });
  const [loading, setLoading] = useState(true);

  const isPdg = capabilities.globalAdmin;
  const isResponsableDistrict = can("system.role_responsable_district");
  const isResponsableCommercial = can("system.role_responsable_commercial");
  const isChefEquipe = can("system.role_chef_equipe");
  const isCommercial = can("system.role_commercial");
  const isTechnique = can("system.role_technique");

  useEffect(() => {
    if (!user) return;
    fetchZoneStats();
  }, [user?.id, isPdg, isResponsableDistrict, isResponsableCommercial, isChefEquipe, isCommercial, isTechnique]);

  const fetchZoneStats = async () => {
    try {
      if (isPdg) {
        const [{ count: sc }, { data: pl }, { data: pa }, { count: eq }] = await Promise.all([
          (supabase as any).from("clients").select("*", { count: "exact", head: true }),
          (supabase as any).from("plantations").select("superficie_ha, statut_global"),
          (supabase as any).from("paiements").select("montant, statut"),
          (supabase as any).from("equipes").select("*", { count: "exact", head: true }),
        ]);

        setStats({
          totalClients: sc || 0,
          totalPlantations: pl?.length || 0,
          totalHectares: pl?.reduce((s: number, p: any) => s + (p.superficie_ha || 0), 0) || 0,
          totalPaiements: pa?.filter((p: any) => p.statut === "valide").reduce((s: number, p: any) => s + (p.montant || 0), 0) || 0,
          paiementsEnAttente: pa?.filter((p: any) => p.statut === "en_attente").length || 0,
          plantationsEnProduction: pl?.filter((p: any) => p.statut_global === "en_production").length || 0,
          equipes: eq || 0,
          zoneName: "Vue globale — Toutes les zones",
        });
      } else if (isResponsableDistrict) {
        const [{ data: profile }, { data: assignedZones }] = await Promise.all([
          (supabase as any).from("profiles").select("district_id").eq("user_id", user!.id).maybeSingle(),
          (supabase as any).from("zone_assignments").select("zone_id").eq("user_id", user!.id).eq("zone_type", "district"),
        ]);
        const districtIds = [...new Set([
          profile?.district_id,
          ...(assignedZones || []).map((zone: any) => zone.zone_id),
        ].filter(Boolean))] as string[];

        if (districtIds.length === 0) {
          setStats({ totalClients: 0, totalPlantations: 0, totalHectares: 0,
            totalPaiements: 0, paiementsEnAttente: 0, plantationsEnProduction: 0,
            equipes: 0, zoneName: "Aucun district assigné" });
          setLoading(false);
          return;
        }

        const [{ data: districtRows }, { data: clients }, { data: plantations }, { data: teams }] = await Promise.all([
          (supabase as any).from("districts").select("nom").in("id", districtIds),
          (supabase as any).from("clients").select("id").in("district_id", districtIds),
          (supabase as any).from("plantations").select("id,superficie_ha,statut_global").in("district_id", districtIds),
          (supabase as any).rpc("get_team_directory_for_current_user"),
        ]);
        const plantationIds = (plantations || []).map((p: any) => p.id);
        const { data: paiements } = plantationIds.length
          ? await (supabase as any).from("paiements").select("montant,statut").in("plantation_id", plantationIds)
          : { data: [] };

        setStats({
          totalClients: clients?.length || 0,
          totalPlantations: plantations?.length || 0,
          totalHectares: plantations?.reduce((sum: number, p: any) => sum + (Number(p.superficie_ha) || 0), 0) || 0,
          totalPaiements: paiements?.filter((p: any) => p.statut === "valide").reduce((sum: number, p: any) => sum + (Number(p.montant) || 0), 0) || 0,
          paiementsEnAttente: paiements?.filter((p: any) => p.statut === "en_attente").length || 0,
          plantationsEnProduction: plantations?.filter((p: any) => p.statut_global === "en_production").length || 0,
          equipes: teams?.length || 0,
          zoneName: (districtRows || []).map((district: any) => district.nom).join(", ") || "District assigné",
        });
      } else if (isResponsableCommercial || isChefEquipe || isCommercial || isTechnique) {
        const { data: zones } = await (supabase as any)
          .from("zone_assignments").select("zone_id, zone_type").eq("user_id", user!.id);

        if (!zones || zones.length === 0) {
          setStats({ totalClients: 0, totalPlantations: 0, totalHectares: 0,
            totalPaiements: 0, paiementsEnAttente: 0, plantationsEnProduction: 0,
            equipes: 0, zoneName: "Aucune zone assignée" });
          setLoading(false);
          return;
        }

        const zoneIds = zones.map((z: any) => z.zone_id);
        const zoneType = zones[0]?.zone_type;

        let zoneName = "";
        const tableMap: Record<string, string> = { district: "districts", region: "regions", departement: "departements", sous_prefecture: "sous_prefectures" };
        const table = tableMap[zoneType];
        if (table) {
          const { data: zoneData } = await (supabase as any).from(table).select("nom").in("id", zoneIds);
          zoneName = zoneData?.map((z: any) => z.nom).join(", ") || "";
        }

        const colMap: Record<string, string> = { district: "district_id", region: "region_id", departement: "departement_id", sous_prefecture: "sous_prefecture_id" };
        const col = colMap[zoneType] || "district_id";

        const [{ data: clients }, { data: plantations }] = await Promise.all([
          (supabase as any).from("clients").select("id").in(col, zoneIds),
          (supabase as any).from("plantations").select("id,superficie_ha, statut_global").in(col, zoneIds),
        ]);
        const plantationIds=(plantations||[]).map((p:any)=>p.id);
        const { data: paiements } = plantationIds.length
          ? await (supabase as any).from("paiements").select("montant, statut").in("plantation_id", plantationIds)
          : { data: [] };

        setStats({
          totalClients: clients?.length || 0,
          totalPlantations: plantations?.length || 0,
          totalHectares: plantations?.reduce((s: number, p: any) => s + (p.superficie_ha || 0), 0) || 0,
          totalPaiements: paiements?.filter((p: any) => p.statut === "valide").reduce((s: number, p: any) => s + (p.montant || 0), 0) || 0,
          paiementsEnAttente: paiements?.filter((p: any) => p.statut === "en_attente").length || 0,
          plantationsEnProduction: plantations?.filter((p: any) => p.statut_global === "en_production").length || 0,
          equipes: 0,
          zoneName,
        });
      }
    } catch (error) {
      console.error("Error fetching zone stats:", error);
    } finally {
      setLoading(false);
    }
  };

  const formatMontant = (m: number) =>
    new Intl.NumberFormat("fr-FR", { style: "currency", currency: "XOF", maximumFractionDigits: 0 }).format(m);

  if (loading) return null;

  const roleLabel = isPdg ? "PDG" : isResponsableDistrict ? "Responsable de district" : isResponsableCommercial ? "Responsable Commercial" : isChefEquipe ? "Chef d'Équipe" : isTechnique ? "Technique" : "Commercial";
  const zoneLevel = isPdg ? "Global" : isResponsableDistrict ? "District" : isResponsableCommercial ? "Régions" : isChefEquipe ? "Départements" : "Sous-préfectures";

  const showCommercialKPIs = isCommercial || isResponsableCommercial || isResponsableDistrict;
  const showTechKPIs = isTechnique || isResponsableCommercial || isResponsableDistrict;

  return (
    <Card className="border-primary/20 bg-primary/5">
      <CardHeader className="pb-2">
        <CardTitle className="flex items-center gap-2 text-sm sm:text-base">
          <Target className="h-4 w-4 text-primary" />
          Périmètre — {roleLabel}
          <Badge variant="outline" className="ml-auto text-xs">{zoneLevel}</Badge>
        </CardTitle>
        {stats.zoneName && (
          <p className="text-xs text-muted-foreground flex items-center gap-1">
            <MapPin className="h-3 w-3" /> {stats.zoneName}
          </p>
        )}
      </CardHeader>
      <CardContent>
        <MetricProgressList items={[
          ...(showCommercialKPIs ? [
            { label: "Clients de ma zone", value: stats.totalClients, color: "bg-emerald-600" },
            { label: "Encaissés — zone", value: formatMontant(stats.totalPaiements), progress: 100, color: "bg-amber-600" },
          ] : []),
          ...(showTechKPIs ? [
            { label: "Plantations — zone", value: stats.totalPlantations, color: "bg-green-700" },
            { label: "Hectares — zone", value: stats.totalHectares.toFixed(1) + " ha", progress: 100, color: "bg-teal-600" },
          ] : []),
          ...(!showCommercialKPIs && !showTechKPIs ? [
            { label: "Clients", value: stats.totalClients, color: "bg-emerald-600" },
            { label: "Plantations", value: stats.totalPlantations, color: "bg-green-700" },
          ] : []),
        ]} />
      </CardContent>
    </Card>
  );
};
