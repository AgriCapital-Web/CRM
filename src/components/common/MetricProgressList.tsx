import { Link } from "react-router-dom";
import type { ReactNode } from "react";

export interface MetricProgressItem {
  label: string;
  value: ReactNode;
  progress?: number;
  color?: string;
  href?: string;
}

interface MetricProgressListProps {
  items: MetricProgressItem[];
  className?: string;
}

export function MetricProgressList({ items, className = "" }: MetricProgressListProps) {
  const max = Math.max(1, ...items.map((item) => Number(item.progress ?? item.value) || 0));
  return (
    <div className={`min-w-0 divide-y divide-border border-y border-border ${className}`}>
      {items.map((item) => {
        const raw = Number(item.progress ?? item.value) || 0;
        const width = Math.max(0, Math.min(100, item.progress === undefined ? raw / max * 100 : raw));
        const row = (
          <div className="min-w-0 py-2">
            <div className="mb-1 flex min-w-0 items-center justify-between gap-3">
              <span className="min-w-0 truncate text-xs font-medium text-muted-foreground">{item.label}</span>
              <strong className="shrink-0 whitespace-nowrap text-xs font-bold tabular-nums text-foreground">{item.value}</strong>
            </div>
            <div className="h-1.5 overflow-hidden rounded-full bg-slate-200">
              <div className={`h-full rounded-full ${item.color || "bg-emerald-600"}`} style={{ width: width + "%" }} />
            </div>
          </div>
        );
        return item.href ? <Link key={item.label} to={item.href} className="block hover:bg-muted/30">{row}</Link> : <div key={item.label}>{row}</div>;
      })}
    </div>
  );
}
