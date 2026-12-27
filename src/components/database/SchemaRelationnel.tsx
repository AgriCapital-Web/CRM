import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Database, RefreshCw, Search, ZoomIn, ZoomOut, Maximize2, Download, KeyRound, Link2, Table2, X, ChevronRight } from "lucide-react";

type SchemaColumn = { name: string; type: string; nullable: boolean; default_value: string | null; primary_key: boolean; foreign_key: boolean };
type SchemaTable = { schema: string; name: string; kind: string; columns: SchemaColumn[] };
type SchemaRelation = { name: string; source_table: string; source_column: string; target_table: string; target_column: string; on_update: string; on_delete: string };
type SchemaPayload = { tables: SchemaTable[]; relations: SchemaRelation[]; generated_at: string };
const PALETTE = ["#036E35", "#D69A32", "#3976A8", "#7656A5", "#168B88", "#B56B36", "#64748B", "#9A5B79"];
const GROUPS = [
  { label: "Clients & développement commercial", match: /client|prospect|lead|acquisition|offre|promotion|bonus_referencement/i },
  { label: "Foncier & plantations", match: /foncier|parcelle|plantation|proprietaire|domaine|convention|lot_hectare|acremap|beneficiaire|campement|village|region|district|departement|sous_prefecture/i },
  { label: "Finances & rémunérations", match: /finance|paiement|commission|portefeuille|remboursement|retrait|transaction|budget|salaire|paie|remuneration|depense|grille/i },
  { label: "Équipes & ressources humaines", match: /profile|equipe|personnel|role|permission|workspace_job|workspace_leave|workspace_objective|workspace_performance|workspace_reporting|carte_personnel|zone_assignment/i },
  { label: "Contrats & documents", match: /contract|contrat|document|signature|account_request|cotitulaire|mandataire/i },
  { label: "Communication & notifications", match: /mail|message|conversation|notification|push|ticket|meeting|reunion|inspiration/i },
  { label: "Pilotage & stratégie", match: /strategic|decision|audit|activity|historique|journal|configuration/i },
];
const groupFor = (name: string) => GROUPS.findIndex(g => g.match.test(name)) >= 0 ? GROUPS.findIndex(g => g.match.test(name)) : 7;
const shortType = (value: string) => value.replace(/^character varying/, "varchar").replace(/^timestamp with time zone$/, "timestamptz").replace(/^timestamp without time zone$/, "timestamp").replace(/^USER-DEFINED$/, "enum").replace(/^ARRAY$/, "array");
const esc = (value: string) => value.replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c] || c));

export default function SchemaRelationnel() {
  const [schema, setSchema] = useState<SchemaPayload | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [query, setQuery] = useState("");
  const [moduleFilter, setModuleFilter] = useState("all");
  const [selected, setSelected] = useState<string | null>(null);
  const [zoom, setZoom] = useState(1);
  const [showRelations, setShowRelations] = useState(true);
  const svgRef = useRef<SVGSVGElement>(null);

  const load = useCallback(async () => {
    setLoading(true); setError("");
    const { data, error: rpcError } = await (supabase as any).rpc("get_database_schema");
    if (rpcError) setError(rpcError.message || "Lecture du schéma impossible.");
    else if (!data?.tables) setError("Le schéma n’a pas pu être chargé.");
    else { setSchema(data as SchemaPayload); setSelected(current => current && data.tables.some((t: SchemaTable) => t.name === current) ? current : null); }
    setLoading(false);
  }, []);
  useEffect(() => { void load(); }, [load]);

  const allTables = schema?.tables || [];
  const allRelations = schema?.relations || [];
  const visibleNames = useMemo(() => {
    const term = query.trim().toLocaleLowerCase("fr");
    const matches = allTables.filter(t => (moduleFilter === "all" || String(groupFor(t.name)) === moduleFilter) && (!term || t.name.toLocaleLowerCase("fr").includes(term) || t.columns.some(c => c.name.toLocaleLowerCase("fr").includes(term))));
    if (!term) return new Set(matches.map(t => t.name));
    const related = new Set(matches.map(t => t.name));
    allRelations.forEach(r => { if (related.has(r.source_table)) related.add(r.target_table); if (related.has(r.target_table)) related.add(r.source_table); });
    return related;
  }, [allTables, allRelations, query, moduleFilter]);
  const visibleTables = allTables.filter(t => visibleNames.has(t.name));
  const grouped = useMemo(() => {
    const out: SchemaTable[][] = Array.from({ length: 8 }, () => []);
    visibleTables.forEach(t => out[groupFor(t.name)].push(t));
    out.forEach(g => g.sort((a,b) => a.name.localeCompare(b.name)));
    return out;
  }, [visibleTables]);
  const positions = useMemo(() => {
    const map = new Map<string, { x:number; y:number }>();
    grouped.forEach((group, gi) => group.forEach((table, index) => map.set(table.name, { x: 44 + gi * 326, y: 92 + index * 116 })));
    return map;
  }, [grouped]);
  const maxRows = Math.max(1, ...grouped.map(g => g.length));
  const canvasWidth = 44 + 8 * 326;
  const canvasHeight = 110 + maxRows * 116;
  const activeTable = allTables.find(t => t.name === selected) || null;
  const related = activeTable ? allRelations.filter(r => r.source_table === activeTable.name || r.target_table === activeTable.name) : [];
  const stats = { tables: allTables.length, columns: allTables.reduce((n,t) => n + t.columns.length,0), relations: allRelations.length };

  const exportSvg = () => {
    if (!svgRef.current) return;
    const clone = svgRef.current.cloneNode(true) as SVGSVGElement;
    clone.setAttribute("xmlns", "http://www.w3.org/2000/svg");
    clone.setAttribute("width", String(canvasWidth)); clone.setAttribute("height", String(canvasHeight));
    const blob = new Blob([new XMLSerializer().serializeToString(clone)], { type: "image/svg+xml;charset=utf-8" });
    const url = URL.createObjectURL(blob); const a = document.createElement("a"); a.href = url; a.download = "agricapital-schema-relationnel.svg"; a.click(); URL.revokeObjectURL(url);
  };

  const matchingRelations = showRelations ? allRelations.filter(r => visibleNames.has(r.source_table) && visibleNames.has(r.target_table)) : [];
  return <div className="space-y-4">
    <div className="flex flex-col gap-3 rounded-2xl border bg-card p-3 sm:p-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2"><div className="rounded-xl bg-[#036E35]/10 p-2 text-[#036E35]"><Database className="h-5 w-5"/></div><div><h2 className="font-semibold">Cartographie relationnelle</h2><p className="text-xs text-muted-foreground">Structure réelle de PostgreSQL · schéma public</p></div></div>
        <div className="flex flex-wrap gap-2"><Button size="sm" variant="outline" onClick={exportSvg} disabled={!schema}><Download className="mr-1.5 h-4 w-4"/>SVG</Button><Button size="sm" variant="outline" onClick={() => void load()} disabled={loading}><RefreshCw className={`mr-1.5 h-4 w-4 ${loading ? "animate-spin" : ""}`}/>Actualiser</Button></div>
      </div>
      <div className="grid grid-cols-3 gap-2">
        {[["Tables",stats.tables],["Colonnes",stats.columns],["Relations FK",stats.relations]].map(([label,value])=><div key={label} className="rounded-xl bg-muted/60 px-3 py-2"><div className="text-xl font-bold tabular-nums text-[#036E35]">{schema ? value : "—"}</div><div className="text-[11px] text-muted-foreground">{label}</div></div>)}
      </div>
      <div className="grid gap-2 sm:grid-cols-[minmax(0,1fr)_260px_auto]">
        <div className="relative"><Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground"/><Input value={query} onChange={e=>setQuery(e.target.value)} placeholder="Rechercher une table ou une colonne…" className="pl-9"/></div>
        <Select value={moduleFilter} onValueChange={setModuleFilter}><SelectTrigger><SelectValue placeholder="Tous les domaines"/></SelectTrigger><SelectContent><SelectItem value="all">Tous les domaines</SelectItem>{[...GROUPS.map((g,i)=>({label:g.label,value:String(i)})),{label:"Autres & référentiels",value:"7"}].map(g=><SelectItem key={g.value} value={g.value}>{g.label}</SelectItem>)}</SelectContent></Select>
        <Button variant={showRelations ? "default" : "outline"} size="sm" onClick={()=>setShowRelations(v=>!v)} className={showRelations ? "bg-[#036E35] hover:bg-[#02572a]" : ""}><Link2 className="mr-1.5 h-4 w-4"/>Liaisons</Button>
      </div>
      <div className="flex flex-wrap items-center gap-2 text-[11px] text-muted-foreground"><span className="font-semibold text-foreground">Légende</span><Badge variant="outline" className="gap-1"><KeyRound className="h-3 w-3 text-[#D69A32]"/>PK</Badge><Badge variant="outline" className="gap-1"><Link2 className="h-3 w-3 text-[#3976A8]"/>FK</Badge><span className="ml-auto">{visibleTables.length} table(s) affichée(s)</span></div>
    </div>
    {error && <div className="rounded-xl border border-destructive/30 bg-destructive/5 p-3 text-sm text-destructive">{error}</div>}
    {loading && !schema && <div className="flex min-h-56 items-center justify-center gap-2 text-sm text-muted-foreground"><RefreshCw className="h-4 w-4 animate-spin"/>Lecture de la structure…</div>}
    {!loading && schema && <div className="grid min-w-0 gap-3 xl:grid-cols-[minmax(0,1fr)_320px]">
      <div className="min-w-0 overflow-hidden rounded-2xl border bg-[#F7F9F7]">
        <div className="flex items-center justify-between gap-2 border-b bg-white/90 px-3 py-2">
          <span className="text-xs font-semibold text-slate-600">Plan de câblage · {visibleTables.length} tables · {matchingRelations.length} liaisons</span>
          <div className="flex items-center gap-1"><Button size="icon" variant="ghost" className="h-8 w-8" onClick={()=>setZoom(z=>Math.max(.45,z-.15))}><ZoomOut className="h-4 w-4"/></Button><span className="w-12 text-center text-xs tabular-nums">{Math.round(zoom*100)}%</span><Button size="icon" variant="ghost" className="h-8 w-8" onClick={()=>setZoom(z=>Math.min(1.8,z+.15))}><ZoomIn className="h-4 w-4"/></Button><Button size="icon" variant="ghost" className="h-8 w-8" onClick={()=>setZoom(1)}><Maximize2 className="h-4 w-4"/></Button></div>
        </div>
        <div className="max-h-[72vh] min-h-[420px] overflow-auto">
          <svg ref={svgRef} width={canvasWidth*zoom} height={canvasHeight*zoom} viewBox={`0 0 ${canvasWidth} ${canvasHeight}`} role="img" aria-label="Diagramme des tables et relations PostgreSQL" className="block" style={{maxWidth:"none",backgroundImage:"radial-gradient(#d7e1d9 0.8px, transparent 0.8px)",backgroundSize:"18px 18px"}}>
            <defs><marker id="schema-arrow" markerWidth="7" markerHeight="7" refX="6" refY="3" orient="auto"><path d="M0,0 L6,3 L0,6" fill="none" stroke="#8A9B90" strokeWidth="1.2"/></marker></defs>
            {GROUPS.concat([{label:"Autres & référentiels",match:/.*/}]).map((g,gi)=>grouped[gi].length>0 && <g key={g.label}><rect x={24+gi*326} y="20" width="300" height={canvasHeight-38} rx="14" fill={PALETTE[gi]+"08"} stroke={PALETTE[gi]+"30"} strokeDasharray="4 5"/><text x={40+gi*326} y="48" fontSize="12" fontWeight="700" fill={PALETTE[gi]}>{g.label.length>31 ? g.label.slice(0,29)+"…" : g.label}</text><text x={300+gi*326} y="48" textAnchor="end" fontSize="10" fill="#718078">{grouped[gi].length}</text></g>)}
            {matchingRelations.map((r,i)=>{const a=positions.get(r.source_table),b=positions.get(r.target_table);if(!a||!b)return null;const sx=a.x+258,sy=a.y+45,tx=b.x,ty=b.y+45;const bend=Math.max(35,Math.abs(tx-sx)*.42);return <path key={r.name+String(i)} d={`M ${sx} ${sy} C ${sx+bend} ${sy}, ${tx-bend} ${ty}, ${tx} ${ty}`} fill="none" stroke={selected===r.source_table||selected===r.target_table?"#036E35":"#91A49A"} strokeWidth={selected===r.source_table||selected===r.target_table?2.1:1.05} opacity={(selected && selected!==r.source_table && selected!==r.target_table) ? 0.16 : 0.48} markerEnd="url(#schema-arrow)"><title>{r.source_table}.{r.source_column} → {r.target_table}.{r.target_column}</title></path>})}
            {visibleTables.map(t=>{const p=positions.get(t.name)!;const gi=groupFor(t.name),isSelected=selected===t.name;const pk=t.columns.filter(c=>c.primary_key).length,fk=t.columns.filter(c=>c.foreign_key).length;return <g key={t.name} onClick={()=>setSelected(t.name)} className="cursor-pointer"><rect x={p.x} y={p.y} width="258" height="92" rx="10" fill={isSelected?"#ECF7EF":"#FFFFFF"} stroke={isSelected?"#036E35":"#D6DFD8"} strokeWidth={isSelected?2.2:1.1}/><rect x={p.x} y={p.y} width="5" height="92" rx="2" fill={PALETTE[gi]}/><text x={p.x+15} y={p.y+22} fontSize="12" fontWeight="700" fill="#1E3026">{t.name.length>29?t.name.slice(0,27)+"…":t.name}</text><text x={p.x+15} y={p.y+39} fontSize="9" fill="#718078">{t.kind==="v"?"VUE":t.kind==="m"?"VUE MATÉRIALISÉE":"TABLE"} · {t.columns.length} colonnes</text><line x1={p.x+14} y1={p.y+47} x2={p.x+244} y2={p.y+47} stroke="#E6ECE7"/><text x={p.x+15} y={p.y+65} fontSize="9" fill="#B17B21">{pk} PK</text><text x={p.x+58} y={p.y+65} fontSize="9" fill="#3976A8">{fk} FK</text><text x={p.x+244} y={p.y+65} textAnchor="end" fontSize="9" fill="#87948C">DÉTAILS ›</text><text x={p.x+15} y={p.y+82} fontSize="9" fill="#849188">{t.columns.slice(0,3).map(c=>c.name).join(" · ").slice(0,38)}</text></g>})}
            {!visibleTables.length && <text x="80" y="110" fill="#64748B" fontSize="14">Aucune table ne correspond à la recherche.</text>}
          </svg>
        </div>
      </div>
      <aside className="min-w-0 rounded-2xl border bg-card">
        {activeTable ? <><div className="flex items-start justify-between border-b p-4"><div className="min-w-0"><div className="mb-1 flex items-center gap-2 text-xs text-muted-foreground"><Table2 className="h-4 w-4"/>Table PostgreSQL</div><h3 className="break-all text-base font-bold text-[#036E35]">{activeTable.name}</h3><p className="text-xs text-muted-foreground">{activeTable.schema} · {activeTable.columns.length} colonnes</p></div><Button size="icon" variant="ghost" className="h-8 w-8" onClick={()=>setSelected(null)}><X className="h-4 w-4"/></Button></div><div className="border-b p-3"><div className="mb-2 text-xs font-semibold">Relations ({related.length})</div><div className="space-y-1.5">{related.map((r,i)=><button key={r.name+i} onClick={()=>setSelected(r.source_table===activeTable.name?r.target_table:r.source_table)} className="flex w-full items-center gap-2 rounded-lg bg-muted/60 p-2 text-left text-[11px] hover:bg-[#036E35]/10"><Link2 className="h-3.5 w-3.5 shrink-0 text-[#036E35]"/><span className="min-w-0 flex-1 break-all">{r.source_table}.{r.source_column} → {r.target_table}.{r.target_column}</span><ChevronRight className="h-3 w-3 shrink-0"/></button>)}{!related.length&&<p className="text-xs text-muted-foreground">Aucune clé étrangère déclarée.</p>}</div></div><div className="max-h-[48vh] overflow-auto p-3"><div className="mb-2 text-xs font-semibold">Colonnes</div><div className="space-y-1">{activeTable.columns.map(c=><div key={c.name} className="flex items-center gap-2 rounded-lg border px-2 py-2 text-[11px]"><div className="flex min-w-0 flex-1 items-center gap-1.5">{c.primary_key&&<KeyRound className="h-3 w-3 shrink-0 text-[#D69A32]"/>}{c.foreign_key&&<Link2 className="h-3 w-3 shrink-0 text-[#3976A8]"/>}<span className="break-all font-medium">{c.name}</span></div><span className="shrink-0 text-muted-foreground">{shortType(c.type)}</span>{!c.nullable&&<span className="text-[9px] font-semibold text-[#036E35]">NN</span>}</div>)}</div></div></>:<div className="flex min-h-64 flex-col items-center justify-center p-6 text-center"><div className="mb-3 rounded-2xl bg-[#036E35]/10 p-3 text-[#036E35]"><Table2 className="h-6 w-6"/></div><h3 className="font-semibold">Détails d’une table</h3><p className="mt-1 text-xs text-muted-foreground">Sélectionnez un bloc dans le diagramme pour afficher ses colonnes et ses relations.</p></div>}
      </aside>
    </div>}
    {schema && matchingRelations.length > 0 && (
      <section className="rounded-2xl border bg-card p-3 sm:p-4">
        <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
          <div>
            <h3 className="text-sm font-semibold">Relations PostgreSQL déclarées</h3>
            <p className="text-xs text-muted-foreground">Clés étrangères réelles, colonnes liées et règles référentielles.</p>
          </div>
          <Badge variant="outline">{matchingRelations.length} relation(s)</Badge>
        </div>
        <div className="max-h-[28rem] overflow-y-auto">
          <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
            {matchingRelations.map((r, i) => (
              <button key={r.name + String(i)} type="button" onClick={() => setSelected(r.source_table)}
                className="min-w-0 rounded-xl border p-3 text-left transition-colors hover:border-[#036E35]/50 hover:bg-[#036E35]/5">
                <div className="break-all text-xs font-semibold">{r.source_table}.{r.source_column}</div>
                <div className="my-1 flex items-center gap-1 text-[11px] text-[#036E35]"><Link2 className="h-3 w-3 shrink-0"/>Référence vers</div>
                <div className="break-all text-xs font-semibold">{r.target_table}.{r.target_column}</div>
                <div className="mt-2 border-t pt-2 text-[10px] text-muted-foreground">ON DELETE {r.on_delete} · ON UPDATE {r.on_update}</div>
              </button>
            ))}
          </div>
        </div>
      </section>
    )}
    {schema?.generated_at && <p className="text-right text-[10px] text-muted-foreground">Structure relevée le {new Date(schema.generated_at).toLocaleString("fr-FR")}</p>}
  </div>;
}
