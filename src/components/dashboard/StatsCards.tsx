import { MetricProgressList } from "@/components/common/MetricProgressList";

interface StatsCardsProps {
  stats: {
    totalPlanteurs: number;
    totalPlantations: number;
    totalSuperficie: number;
    totalPaiements: number;
    paiementsEnAttente: number;
    plantationsEnProduction: number;
    evolutionPlanteurs: number;
    tauxProduction: number;
  };
  formatMontant: (m: number) => string;
}

export const StatsCards = ({ stats, formatMontant }: StatsCardsProps) => (
  <MetricProgressList items={[
    { label: "Planteurs inscrits", value: stats.totalPlanteurs, color: "bg-emerald-600" },
    { label: "Plantations · " + Math.round(stats.totalSuperficie).toLocaleString("fr-FR") + " ha", value: stats.totalPlantations, color: "bg-green-700" },
    { label: "Plantations en production · " + stats.tauxProduction + " %", value: stats.plantationsEnProduction, progress: stats.tauxProduction, color: "bg-teal-600" },
    { label: "Paiements · " + stats.paiementsEnAttente + " en attente", value: formatMontant(stats.totalPaiements), progress: 100, color: "bg-amber-600" },
  ]} />
);
