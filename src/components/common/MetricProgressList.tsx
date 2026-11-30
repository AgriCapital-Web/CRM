import { Link } from "react-router-dom";
import type { ReactNode } from "react";

export interface MetricProgressItem {
  label: string;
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

const variants: MetricProgressItem["variant"][] = ["number", "ring", "bar", "segments"];

function getVariant(item: MetricProgressItem, index: number): NonNullable<MetricProgressItem["variant"]> {
  if (item.variant) return item.variant;
  const seed = Array.from(item.label).reduce((sum, char) => sum + char.charCodeAt(0), 0);
  return variants[(seed + index) % variants.length] || "bar";
}

export function MetricProgressList({ items, className = "" }: MetricProgressListProps) {
  const max = Math.max(1, ...items.map((item) => Number(item.progress ?? item.value) || 0));
  const sharedColor = items.length > 1 && items.every((item) => item.color && item.color === items[0].color);

  return (
    <div className={`metric-progress-list min-w-0 ${className}`}>
      {items.map((item, index) => {
        const raw = Number(item.progress ?? item.value) || 0;
        const width = Math.max(0, Math.min(100, item.progress === undefined ? raw / max * 100 : raw));
        const tone = metricTones[index % metricTones.length];
        const barColor = item.color && !sharedColor ? item.color : tone.bar;
        const variant = getVariant(item, index);

        const content = (
          <div className={`metric-progress-item metric-progress-item--${variant} min-w-0 h-full rounded-xl border border-border/70 bg-card px-3 py-2.5 shadow-sm transition-all duration-200 hover:border-primary/30 hover:shadow-md`}>
            {variant === "ring" ? (
              <div className="flex min-w-0 items-center gap-3">
                <div className="metric-ring shrink-0" style={{ background: `conic-gradient(${tone.hex} ${width}%, hsl(var(--muted)) 0)` }} role="img" aria-label={`${item.label} : ${Math.round(width)} %`}>
                  <span>{Math.round(width)}<small>%</small></span>
                </div>
                <div className="min-w-0">
                  <span className="block truncate text-[11px] font-semibold uppercase tracking-wide text-muted-foreground">{item.label}</span>
                  <strong className="mt-0.5 block truncate text-base font-bold tabular-nums text-foreground">{item.value}</strong>
                </div>
              </div>
            ) : variant === "number" ? (
              <div className="flex h-full min-w-0 flex-col justify-between gap-2">
                <span className="truncate text-[11px] font-semibold uppercase tracking-wide text-muted-foreground">{item.label}</span>
                <div className="flex min-w-0 items-end justify-between gap-2">
                  <strong className="min-w-0 truncate text-xl font-extrabold leading-none tracking-tight tabular-nums text-foreground">{item.value}</strong>
                  <span className="mb-0.5 h-2.5 w-2.5 shrink-0 rounded-full" style={{ backgroundColor: tone.hex }} />
                </div>
                <div className="h-1 overflow-hidden rounded-full bg-muted">
                  <div className={`h-full rounded-full ${barColor}`} style={{ width: width + "%" }} />
                </div>
              </div>
            ) : variant === "segments" ? (
              <div className="flex h-full min-w-0 flex-col justify-between gap-2">
                <div className="flex min-w-0 items-center justify-between gap-2">
                  <span className="truncate text-[11px] font-semibold uppercase tracking-wide text-muted-foreground">{item.label}</span>
                  <strong className="shrink-0 text-sm font-bold tabular-nums text-foreground">{item.value}</strong>
                </div>
                <div className="grid grid-cols-10 gap-1" role="img" aria-label={`${item.label} : ${Math.round(width)} %`}>
                  {Array.from({ length: 10 }, (_, segment) => (
                    <span key={segment} className="h-2 rounded-sm" style={{ backgroundColor: segment < Math.round(width / 10) ? tone.hex : "hsl(var(--muted))" }} />
                  ))}
                </div>
              </div>
            ) : (
              <div className="flex h-full min-w-0 flex-col justify-between gap-2">
                <div className="flex min-w-0 items-center justify-between gap-2">
                  <span className="min-w-0 truncate text-[11px] font-semibold uppercase tracking-wide text-muted-foreground">{item.label}</span>
                  <strong className="shrink-0 whitespace-nowrap text-sm font-bold tabular-nums text-foreground">{item.value}</strong>
                </div>
                <div className="h-2.5 overflow-hidden rounded-full bg-muted">
                  <div className={`h-full rounded-full transition-[width] duration-500 ease-out ${barColor}`} style={{ width: width + "%" }} />
                </div>
              </div>
            )}
          </div>
        );

        return item.href
          ? <Link key={item.label + index} to={item.href} className="block h-full rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">{content}</Link>
          : <div key={item.label + index} className="h-full">{content}</div>;
      })}
    </div>
  );
}
