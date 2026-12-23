export const fcfa = (v: number) => new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 0 }).format(Math.round(v)).replace(/\u202f|\u00a0/g, " ") + " FCFA";
export const pct = (v: number, d = 1) => new Intl.NumberFormat("fr-FR", { maximumFractionDigits: d }).format(v * 100) + " %";
export const compact = (v: number) => (v >= 1e6 ? (v / 1e6).toFixed(1).replace(".", ",") + " M" : v >= 1e3 ? Math.round(v / 1e3) + " k" : String(Math.round(v)));
