import { useEffect, useMemo, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Input } from "@/components/ui/input";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Key, Link2, Search, Table2, RefreshCw } from "lucide-react";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";

type Column = { name: string; type: string; nullable: boolean; pk: boolean };
type TableInfo = { name: string; rows: number; columns: Column[] };
type Relation = { from: string; fromCol: string; to: string; toCol: string };

const NODE_W = 210;
const ROW_H = 18;
const HEAD_H = 28;
const MAX_COLS = 9;
const nodeHeight = (table: TableInfo | undefined, fkCols: Set<string>) => {
  if (!table) return HEAD_H + 10;
  const visible = table.columns.filter(c => c.pk || fkCols.has(c.name));
  return HEAD_H + Math.min(Math.max(visible.length, 3), MAX_COLS) * ROW_H + 10;
};

export default function SchemaExplorer() {
  const [tables, setTables] = useState<TableInfo[]>([]);
  const [relations, setRelations] = useState<Relation[]>([]);
  const [selected, setSelected] = useState("clients");
  const [query, setQuery] = useState("");
  const [loading, setLoading] = useState(true);
  const [failed, setFailed] = useState(false);

  const load = async () => {
    setLoading(true); setFailed(false);
    const { data, error } = await (supabase as any).rpc("crm_schema_overview");
    if (error || !data) { setFailed(true); setLoading(false); return; }
    setTables((data.tables || []) as TableInfo[]);
    setRelations((data.relations || []) as Relation[]);
    setLoading(false);
  };
  useEffect(() => { void load(); }, []);

  const byName = useMemo(() => new Map(tables.map(t => [t.name, t])), [tables]);
  const degree = useMemo(() => {
    const map = new Map<string, number>();
    relations.forEach(r => { map.set(r.from, (map.get(r.from) || 0) + 1); map.set(r.to, (map.get(r.to) || 0) + 1); });
    return map;
  }, [relations]);
  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return tables.filter(t => !q || t.name.toLowerCase().includes(q)).sort((a, b) => (degree.get(b.name) || 0) - (degree.get(a.name) || 0) || a.name.localeCompare(b.name));
  }, [tables, query, degree]);

  const parents = useMemo(() => relations.filter(r => r.from === selected && r.to !== selected), [relations, selected]);
  const children = useMemo(() => relations.filter(r => r.to === selected && r.from !== selected), [relations, selected]);
  const current = byName.get(selected);

  const parentNames = Array.from(new Set(parents.map(r => r.to))).slice(0, 12);
  const childNames = Array.from(new Set(children.map(r => r.from))).slice(0, 12);
  const fkColsOf = (name: string) => new Set(relations.filter(r => r.from === name).map(r => r.fromCol).concat(relations.filter(r => r.to === name).map(r => r.toCol)));

  const colX = { left: 10, mid: 320, right: 630 };
  const width = 850;
  const place = (names: string[]) => {
    let y = 12;
    return names.map(name => { const h = nodeHeight(byName.get(name), fkColsOf(name)); const pos = { name, y, h }; y += h + 14; return pos; });
  };
  const left = place(parentNames), right = place(childNames);
  const midH = nodeHeight(current, fkColsOf(selected));
  const stackH = (list: { y: number; h: number }[]) => list.length ? list[list.length - 1].y + list[list.length - 1].h + 12 : 0;
  const height = Math.max(stackH(left), stackH(right), midH + 24, 160);
  const midY = Math.max(12, (height - midH) / 2);

  const edge = (x1: number, y1: number, x2: number, y2: number) => `M${x1},${y1} C${(x1 + x2) / 2},${y1} ${(x1 + x2) / 2},${y2} ${x2},${y2}`;

  const renderNode = (name: string, x: number, y: number, accent: boolean) => {
    const table = byName.get(name);
    const fk = fkColsOf(name);
    const cols = (table?.columns || []).filter(c => c.pk || fk.has(c.name)).slice(0, MAX_COLS);
    const h = nodeHeight(table, fk);
    return <g key={name + x} transform={`translate(${x},${y})`} className="cursor-pointer" onClick={() => setSelected(name)}>
      <rect width={NODE_W} height={h} rx={10} className={accent ? "fill-primary/10 stroke-primary" : "fill-card stroke-border"} strokeWidth={accent ? 2 : 1} />
      <rect width={NODE_W} height={HEAD_H} rx={10} className={accent ? "fill-primary" : "fill-muted"} />
      <text x={10} y={18} className={accent ? "fill-primary-foreground text-[12px] font-semibold" : "fill-foreground text-[12px] font-semibold"}>{name.length > 26 ? name.slice(0, 25) + "…" : name}</text>
      {cols.map((c, i) => <text key={c.name} x={12} y={HEAD_H + 16 + i * ROW_H} className="fill-muted-foreground text-[11px]">{c.pk ? "🔑 " : "↗ "}{c.name.length > 26 ? c.name.slice(0, 25) + "…" : c.name}</text>)}
    </g>;
  };

  return <div className="grid gap-4 lg:grid-cols-[280px_1fr]">
    <div className="min-w-0 space-y-3 rounded-2xl border bg-card p-3">
      <div className="relative"><Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" /><Input value={query} onChange={e => setQuery(e.target.value)} placeholder="Rechercher une table" className="pl-9" /></div>
      <p className="text-xs text-muted-foreground">{tables.length} tables · {relations.length} liens</p>
      <ul className="max-h-[60vh] space-y-1 overflow-y-auto pr-1">
        {loading && <li className="py-6 text-center text-sm text-muted-foreground">Chargement…</li>}
        {filtered.map(t => <li key={t.name}><button type="button" onClick={() => setSelected(t.name)} className={`flex w-full items-center justify-between gap-2 rounded-lg px-2.5 py-2 text-left text-sm transition ${t.name === selected ? "bg-primary text-primary-foreground" : "hover:bg-muted"}`}><span className="flex min-w-0 items-center gap-2"><Table2 className="h-4 w-4 shrink-0" /><span className="truncate">{t.name}</span></span><span className="text-[11px] opacity-70">{degree.get(t.name) || 0}</span></button></li>)}
      </ul>
    </div>

    <div className="min-w-0 space-y-4">
      {failed && <div className="flex items-center justify-between gap-3 rounded-2xl border border-destructive/40 bg-destructive/5 p-4 text-sm"><span>Schéma indisponible</span><Button size="sm" variant="outline" onClick={() => void load()}><RefreshCw className="mr-2 h-4 w-4" />Réessayer</Button></div>}
      {current && <>
        <div className="overflow-x-auto rounded-2xl border bg-card p-2">
          <svg viewBox={`0 0 ${width} ${height}`} className="h-auto w-full min-w-[640px]" role="img" aria-label={`Relations de ${selected}`}>
            {left.map(n => <path key={"l" + n.name} d={edge(colX.left + NODE_W, n.y + HEAD_H / 2, colX.mid, midY + HEAD_H / 2)} className="fill-none stroke-primary/50" strokeWidth={1.5} />)}
            {right.map(n => <path key={"r" + n.name} d={edge(colX.mid + NODE_W, midY + HEAD_H / 2, colX.right, n.y + HEAD_H / 2)} className="fill-none stroke-primary/50" strokeWidth={1.5} />)}
            {left.map(n => renderNode(n.name, colX.left, n.y, false))}
            {right.map(n => renderNode(n.name, colX.right, n.y, false))}
            {renderNode(selected, colX.mid, midY, true)}
          </svg>
          {parentNames.length === 0 && childNames.length === 0 && <p className="p-3 text-center text-sm text-muted-foreground">Aucun lien</p>}
        </div>
        <div className="grid gap-3 md:grid-cols-2">
          <section className="rounded-2xl border bg-card p-3"><h3 className="mb-2 flex items-center gap-2 text-sm font-semibold"><Link2 className="h-4 w-4 text-primary" />Dépend de</h3>
            <ul className="space-y-1 text-sm">{parents.length === 0 ? <li className="text-muted-foreground">Aucune</li> : parents.map(r => <li key={r.fromCol + r.to}><button type="button" className="text-left hover:underline" onClick={() => setSelected(r.to)}><span className="font-medium">{r.to}</span> <span className="text-muted-foreground">via {r.fromCol}</span></button></li>)}</ul></section>
          <section className="rounded-2xl border bg-card p-3"><h3 className="mb-2 flex items-center gap-2 text-sm font-semibold"><Link2 className="h-4 w-4 text-primary" />Utilisée par</h3>
            <ul className="space-y-1 text-sm">{children.length === 0 ? <li className="text-muted-foreground">Aucune</li> : children.map(r => <li key={r.from + r.fromCol}><button type="button" className="text-left hover:underline" onClick={() => setSelected(r.from)}><span className="font-medium">{r.from}</span> <span className="text-muted-foreground">via {r.fromCol}</span></button></li>)}</ul></section>
        </div>
        <section className="rounded-2xl border bg-card">
          <div className="flex items-center justify-between gap-2 border-b p-3"><h3 className="font-semibold">{current.name}</h3><Badge variant="outline">{current.rows.toLocaleString("fr-FR")} ligne(s)</Badge></div>
          <div className="overflow-x-auto"><Table paginate={false} searchable={false} className="w-full text-sm"><TableHeader><TableRow className="text-left text-xs text-muted-foreground"><TableHead className="p-2.5">Colonne</TableHead><TableHead className="p-2.5">Type</TableHead><TableHead className="p-2.5">Obligatoire</TableHead></TableRow></TableHeader>
            <TableBody>{current.columns.map(c => <TableRow key={c.name} className="border-t"><TableCell className="p-2.5 font-medium">{c.pk && <Key className="mr-1 inline h-3.5 w-3.5 text-amber-500" />}{c.name}</TableCell><TableCell className="p-2.5 text-muted-foreground">{c.type}</TableCell><TableCell className="p-2.5">{c.nullable ? "" : "Oui"}</TableCell></TableRow>)}</TableBody></Table></div>
        </section>
      </>}
    </div>
  </div>;
}
