import { Link } from "react-router-dom";
import type { ReactNode } from "react";

export interface MetricProgressItem {
  label: string;
  mobileLabel?: string;
  value: ReactNode;
  progress?: number;
  color?: string;
  href?: string;
  variant?: "bar" | "ring" | "number" | "segments";
}

interface MetricProgressListProps {
  items: MetricProgressItem[];
  className?: string;
}

const metricTones = [
  { bar: "bg-emerald-600", hex: "#059669" },
  { bar: "bg-sky-600", hex: "#0284c7" },
  { bar: "bg-amber-500", hex: "#d97706" },
  { bar: "bg-violet-600", hex: "#7c3aed" },
  { bar: "bg-rose-600", hex: "#e11d48" },
  { bar: "bg-cyan-600", hex: "#0891b2" },
  { bar: "bg-orange-500", hex: "#ea580c" },
];

function compactMetricLabel(label: string): string {
  return label
    .replace(/chiffre d'affaires/gi, "CA")
    .replace(/prévisionnel/gi, "prévision")
    .replace(/surface réellement plantée/gi, "Surface plantée")
    .replace(/surface restant à planter/gi, "À planter")
    .replace(/interventions réalisées \/ total/gi, "Interventions")
    .replace(/plants mis en terre \/ prévus/gi, "Plants posés / prévus")
    .replace(/taux d'encaissement mensuel/gi, "Taux mensuel")
    .replace(/mensualité prévisionnelle/gi, "Mensualité prévue")
    .replace(/disponibles/gi, "dispo.");
}

function getVariant(item: MetricProgressItem, index: number): NonNullable<MetricProgressItem["variant"]> {
  if (item.variant) return item.variant;
  const label = item.label.toLocaleLowerCase("fr-FR");
  if (/taux|conversion|progression|avancement|rendement|réussite/.test(label)) return "ring";
  if (/répartition|distribution|ventilation|part /.test(label)) return "segments";
  if (/reste|à payer|à encaisser|à planter|solde|objectif|surface/.test(label)) return "bar";
  if (/total|nombre|clients|leads|prospects|plantations|propriétaires|dossiers|commissions|encaissé/.test(label)) return "number";
  return (["number", "bar", "segments"] as const)[index % 3] || "number";
}

export function MetricProgressList({ items, className = "" }: MetricProgressListProps) {
  if (className.split(/\s+/).includes("dashboard-metric-list")) {
    return (
      <div className="divide-y divide-border/70">
        {items.map((item, index) => {
          const content = (
            <div className="flex min-w-0 items-center justify-between gap-3 py-2">
              <span className="min-w-0 flex-1 text-xs font-medium text-muted-foreground sm:text-sm">{item.label}</span>
              <strong className="shrink-0 text-right text-sm font-bold tabular-nums text-foreground sm:text-base">{item.value}</strong>
            </div>
          );
          return item.href
            ? <Link key={item.label + index} to={item.href} className="block rounded-md px-2 transition-colors hover:bg-muted/50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">{content}</Link>
            : <div key={item.label + index} className="px-2">{content}</div>;
        })}
      </div>
    );
  }
  const valueOf = (value: ReactNode) => {
    const parsed = Number(String(value ?? "").replace(/[^0-9,.-]/g, "").replace(",", "."));
    return Number.isFinite(parsed) ? Math.max(0, parsed) : 0;
  };
  const maxValue = Math.max(1, ...items.map((item) => valueOf(item.value)));

  return (
    <div className={`metric-progress-list min-w-0 ${className}`}>
      {items.map((item, index) => {
        const raw = Number(item.progress);
        const valueNumber = valueOf(item.value);
        // Une progression à zéro avec une valeur réelle reste visible :
        // on affiche alors une comparaison relative au sein du groupe.
        const relativeWidth = valueNumber > 0 ? valueNumber / maxValue * 100 : 0;
        const displayPercent = Math.max(0, Math.min(100,
          item.progress !== undefined && Number.isFinite(raw) && (raw > 0 || valueNumber <= 0)
            ? raw
            : relativeWidth
        ));
        // Une valeur positive garde une trace visuelle même sous 2,5 %.
        const width = displayPercent > 0 ? Math.max(2.5, displayPercent) : 0;
        // Un indicateur positif doit toujours allumer au moins un segment, même sous 5 %.
        const activeSegments = width > 0 ? Math.max(1, Math.min(10, Math.ceil(width / 10))) : 0;
        const tone = metricTones[index % metricTones.length];
        const barColor = item.color || tone.bar;
        const variant = getVariant(item, index);
        const content = (
          <div className={`metric-progress-item metric-progress-item--${variant} min-w-0 rounded-xl border border-border/70 bg-card px-3 py-2.5 shadow-sm transition-colors hover:border-primary/30`}>
            <span className="metric-label block text-[11px] font-semibold uppercase tracking-wide text-muted-foreground">
              <span className="metric-label-desktop">{item.label}</span>
              <span className="metric-label-mobile">{item.mobileLabel || compactMetricLabel(item.label)}</span>
            </span>
            <div className="metric-visual-row mt-2 flex min-w-0 items-center gap-3">
              {variant === "ring" ? (
                <div className="metric-ring shrink-0" style={{ background: `conic-gradient(${tone.hex} ${width}%, hsl(var(--muted)) 0)` }} role="img" aria-label={`${item.label} : ${Math.round(displayPercent)} %`}>
                  <span>{Math.round(displayPercent)}<small>%</small></span>
                </div>
              ) : variant === "segments" ? (
                <div className="metric-segments grid min-w-0 flex-1 grid-cols-10 gap-1" role="img" aria-label={`${item.label} : ${Math.round(displayPercent)} %`}>
                  {Array.from({ length: 10 }, (_, segment) => (
                    <span key={segment} className="h-2.5 rounded-sm" style={{ backgroundColor: segment < activeSegments ? tone.hex : "hsl(var(--muted))" }} />
                  ))}
                </div>
              ) : (
                <div className={`metric-bar-track min-w-0 flex-1 overflow-hidden rounded-full bg-muted ${variant === "number" ? "h-2" : "h-2.5"}`}>
                  <div className={`h-full rounded-full transition-[width] duration-500 ease-out ${barColor}`} style={{ width: width + "%" }} />
                </div>
              )}
              <strong className="metric-value min-w-0 shrink-0 text-right text-sm font-bold tabular-nums text-foreground">{item.value}</strong>
            </div>
          </div>
        );
        return item.href
          ? <Link key={item.label + index} to={item.href} className="block min-w-0 rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">{content}</Link>
          : <div key={item.label + index} className="min-w-0">{content}</div>;
      })}
    </div>
  );
}

export default MetricProgressList;
