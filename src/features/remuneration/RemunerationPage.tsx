import { useMemo, useState, type ReactNode } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { Area, AreaChart, Bar, BarChart, CartesianGrid, Cell, Legend, Pie, PieChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { ArrowRight, Banknote, LayoutDashboard, MapPin, Wrench } from "lucide-react";
import logo from "@/assets/logo-agricapital-v2.png";
import { useRemunerationParams } from "./useRemunerationParams";
import * as E from "./engine";
import { compact, fcfa, pct } from "./format";
import type { RemunerationParams } from "./types";

const GREEN = "#00643C", GOLD = "#D6A62E", MINT = "#7FBF9B", SLATE = "#94A3B8";
const PROFILES = [
  { id: "commercial", label: "Commercial", Icon: Banknote },
  { id: "technique", label: "Technique", Icon: Wrench },
  { id: "foncier", label: "Foncier", Icon: MapPin },
] as const;
type Profile = (typeof PROFILES)[number]["id"];

/* ——— briques ——— */
const Card = ({ title, children, className = "" }: { title?: string; children: ReactNode; className?: string }) => (
  <section className={`min-w-0 overflow-hidden rounded-2xl border border-slate-200 bg-white p-3 shadow-sm sm:p-5 ${className}`}>
    {title && <h3 title={title} className="mb-3 truncate whitespace-nowrap text-xs font-extrabold leading-tight text-slate-900 sm:text-sm">{title}</h3>}
    {children}
  </section>
);
const Tile = ({ label, value, sub, dark = false }: { label: string; value: string; sub?: string; dark?: boolean }) => (
  <div className={`min-w-0 overflow-hidden rounded-2xl p-3 sm:p-4 ${dark ? "bg-gradient-to-br from-[#073f30] via-[#00643C] to-[#12805c] text-white shadow-lg" : "border border-slate-200 bg-white"}`}>
    <p className={`truncate whitespace-nowrap text-[9px] font-bold uppercase leading-tight tracking-[.08em] sm:text-[10px] ${dark ? "text-emerald-100" : "text-slate-500"}`}>{label}</p>
    <p className={`mt-1.5 break-words text-lg font-black tabular-nums sm:text-xl ${dark ? "" : "text-[#00643C]"}`}>{value}</p>
    {sub && <p className={`mt-0.5 text-[11px] ${dark ? "text-emerald-100" : "text-slate-400"}`}>{sub}</p>}
  </div>
);
function Num({ label, value, onChange, unit, max }: { label: string; value: number; onChange: (v: number) => void; unit: string; max?: number }) {
  return (
    <label className="block min-w-0">
      <span className="mb-1 flex min-w-0 items-center justify-between gap-2 text-[11px] font-semibold leading-tight text-slate-600"><span className="min-w-0 truncate" title={label}>{label}</span><span className="shrink-0 whitespace-nowrap text-[10px] font-bold text-[#00643C]">{value} {unit}</span></span>
      {max ? <input type="range" min={0} max={max} value={value} onChange={(e) => onChange(Number(e.target.value))} className="h-2 w-full cursor-pointer accent-[#00643C]" aria-label={label} /> : null}
      <input type="number" min={0} inputMode="decimal" value={value} onChange={(e) => onChange(Math.max(0, Number(e.target.value) || 0))}
        className="mt-1.5 h-10 w-full rounded-xl border border-slate-200 px-3 text-sm font-bold tabular-nums outline-none focus:border-[#00643C] focus:ring-4 focus:ring-[#00643C]/10" />
    </label>
  );
}
const tip = { contentStyle: { borderRadius: 12, border: "1px solid #e2e8f0", fontSize: 12 }, formatter: (v: number) => fcfa(v) };

/* ——— vues ——— */
function Overview({ p, offerPrices }: { p: RemunerationParams; offerPrices: any[] }) {
  const plan = useMemo(() => E.planObjectifs(p), [p]);
  const parHa = (["palminvest", "terrapalm"] as const).map((o) => ({
    offre: o === "palminvest" ? "PalmInvest" : "TerraPalm",
    Crédit: E.commissionParHa(p, o, "credit").total,
    Comptant: E.commissionParHa(p, o, "comptant").total,
  }));
  const last = plan[plan.length - 1];
  const parts = [
    { name: "Ventes", value: plan.reduce((s, r) => s + r.ventes, 0), color: GREEN },
    { name: "Recouvrement", value: plan.reduce((s, r) => s + r.recouvrement, 0), color: GOLD },
    { name: "Bonus", value: plan.reduce((s, r) => s + r.bonus, 0), color: MINT },
  ];
  return (
    <div className="space-y-4">
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-5">
        <Tile dark label="Revenu cumulé 36 mois" value={fcfa(last.cumul)} />
        <Tile label="Commission / ha" value={fcfa(p.commissionHa) + " / " + fcfa(p.commissionHaTerraPalm)} sub="PalmInvest / TerraPalm" />
        <Tile label="Recouvrement" value={pct(p.tauxRecouvrement)} sub="de chaque mensualité" />
        <Tile label="Comptant" value={pct(p.tauxComptant)} sub="du montant encaissé" />
        <Tile label="Durée" value={`${p.dureeMois.palminvest} / ${p.dureeMois.palmterroir} mois`} sub="PalmInvest · TerraPalm / PalmTerroir" />
      </div>
      <Card title="Prix à crédit par hectare — catalogue actif">
        <div className="grid gap-2 sm:grid-cols-2">
          {offerPrices.map((offer:any) => {
            const formulas = Array.isArray(offer.formules_prix) ? offer.formules_prix : [];
            return <div key={offer.id} className="rounded-xl border border-slate-200 p-3">
              <p className="mb-2 text-xs font-extrabold text-slate-800">{offer.nom}</p>
              {formulas.length ? <div className="space-y-2">{formulas.map((formula:any,index:number) => <div key={formula.code || index} className="flex items-center justify-between gap-3 text-xs"><span className="min-w-0 truncate text-slate-500">{formula.nom || formula.code || "Formule"}</span><strong className="shrink-0 tabular-nums text-[#00643C]">{Number(formula.montant_total_par_ha || 0)>0?fcfa(Number(formula.montant_total_par_ha)):"À configurer"}</strong></div>)}</div> : <strong className="text-sm tabular-nums text-[#00643C]">{Number(offer.montant_total_par_ha || 0)>0?fcfa(Number(offer.montant_total_par_ha)):"À configurer"}</strong>}
            </div>;
          })}
          {offerPrices.length===0 && <p className="text-xs text-slate-500">Les tarifs seront affichés dès que le catalogue sera disponible.</p>}
        </div>
      </Card>
      <div className="grid gap-4 lg:grid-cols-2">
        <Card title="Commission totale par hectare">
          <ResponsiveContainer width="100%" height={260}>
            <BarChart data={parHa}><CartesianGrid strokeDasharray="3 3" stroke="#eef2f0" /><XAxis dataKey="offre" /><YAxis tickFormatter={compact} /><Tooltip {...tip} /><Legend />
              <Bar dataKey="Crédit" fill={GREEN} radius={[6, 6, 0, 0]} /><Bar dataKey="Comptant" fill={GOLD} radius={[6, 6, 0, 0]} /></BarChart>
          </ResponsiveContainer>
        </Card>
        <Card title="Répartition sur 36 mois">
          <ResponsiveContainer width="100%" height={260}>
            <PieChart><Pie data={parts} dataKey="value" nameKey="name" innerRadius={62} outerRadius={95} paddingAngle={3}>{parts.map((x) => <Cell key={x.name} fill={x.color} />)}</Pie><Tooltip {...tip} /><Legend /></PieChart>
          </ResponsiveContainer>
        </Card>
      </div>
      <Card title="Projection indicative — PalmInvest et TerraPalm sur 36 mois">
        <ResponsiveContainer width="100%" height={280}>
          <AreaChart data={plan}><defs><linearGradient id="cum" x1="0" y1="0" x2="0" y2="1"><stop offset="5%" stopColor={GREEN} stopOpacity={0.35} /><stop offset="95%" stopColor={GREEN} stopOpacity={0} /></linearGradient></defs>
            <CartesianGrid strokeDasharray="3 3" stroke="#eef2f0" /><XAxis dataKey="mois" /><YAxis tickFormatter={compact} /><Tooltip {...tip} labelFormatter={(m) => `Mois ${m}`} />
            <Area type="monotone" dataKey="cumul" name="Cumul" stroke={GREEN} strokeWidth={2.5} fill="url(#cum)" /></AreaChart>
        </ResponsiveContainer>
      </Card>
    </div>
  );
}

function Commercial({ p }: { p: RemunerationParams }) {
  const [v, setV] = useState({ ci: 8, ct: 4, oi: 2, ot: 1, ptE: 0, ptF: 0, m: 600_000, mt: 0, imp: 10 });
  const set = (k: keyof typeof v) => (x: number) => setV((o) => ({ ...o, [k]: x }));
  const r = E.simulerCommercial(p, { haCreditPalmInvest: v.ci, haCreditTerraPalm: v.ct, haComptantPalmInvest: v.oi, haComptantTerraPalm: v.ot, haPalmTerroirEssentielle: v.ptE, haPalmTerroirFlexible: v.ptF, mensualitesEncaissees: v.m, mensualitesEncaisseesTerroir: v.mt, tauxImpayes: v.imp / 100 });
  const parts = [{ name: "Signature", value: r.signature, color: GREEN }, { name: "Comptant", value: r.comptant, color: GOLD }, { name: "Recouvrement", value: r.recouvrement, color: MINT }, { name: "Bonus", value: r.bonus, color: SLATE }];
  const grille = Array.from({ length: 10 }, (_, i) => { const ha = (i + 1) * 5; return { ha, Revenu: ha * (p.partPalmInvest * p.commissionHa + (1 - p.partPalmInvest) * p.commissionHaTerraPalm) + E.bonusPalier(p, ha) }; });
  return (
    <div className="grid gap-4 lg:grid-cols-[1fr_1.15fr]">
      <Card title="Activité du mois">
        <div className="mb-3 space-y-1.5 rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-[11px] leading-relaxed text-emerald-950">
          <p><strong>PalmInvest / TerraPalm :</strong> {fcfa(p.commissionHa)} / {fcfa(p.commissionHaTerraPalm)} FCFA par hectare ; recouvrement de {pct(p.tauxRecouvrement)} sur les mensualités encaissées pendant {p.dureeMois.palminvest} mois. En comptant, {pct(p.tauxComptant)} du montant encaissé remplace le recouvrement.</p>
          <p><strong>PalmTerroir Essentielle :</strong> {fcfa(p.commissionHaTerroirEssentielle)} FCFA/ha, sans mensualité ni recouvrement. <strong>Flexible :</strong> {fcfa(p.commissionHaTerroir)} FCFA/ha + {pct(p.tauxRecouvrementTerroir)} des mensualités encaissées pendant {p.dureeMois.palmterroir} mois.</p>
          <p><strong>Bonus mensuel :</strong> {p.paliersBonus.map(x => x.haParMois + " ha : " + fcfa(x.bonus)).join(" · ")}. Annulé dès {pct(p.seuilImpayesBonus)} d’impayés.</p>
        </div>
        <div className="grid gap-3 sm:grid-cols-2">
          <Num label="PalmInvest crédit" value={v.ci} onChange={set("ci")} unit="ha" max={50} />
          <Num label="TerraPalm crédit" value={v.ct} onChange={set("ct")} unit="ha" max={50} />
          <Num label="PalmInvest comptant" value={v.oi} onChange={set("oi")} unit="ha" max={30} />
          <Num label="TerraPalm comptant" value={v.ot} onChange={set("ot")} unit="ha" max={30} />
          <Num label="PalmTerroir Essentielle" value={v.ptE} onChange={set("ptE")} unit="ha" max={30} />
          <Num label="PalmTerroir Flexible" value={v.ptF} onChange={set("ptF")} unit="ha" max={30} />
          <Num label="Impayés" value={v.imp} onChange={set("imp")} unit="%" max={100} />
          <Num label="Mensualités encaissées" value={v.m} onChange={set("m")} unit="FCFA" />
          <Num label="Mensualités encaissées — Flexible" value={v.mt} onChange={set("mt")} unit="FCFA" />
        </div>
      </Card>
      <div className="space-y-4">
        <Tile dark label="Rémunération estimée du mois" value={fcfa(r.total)} sub={r.bonusAnnule ? "Bonus annulé — impayés ≥ 25 %" : `${r.haTotal} ha vendus`} />
        <Card title="Détail">
          <ResponsiveContainer width="100%" height={210}>
            <PieChart><Pie data={parts} dataKey="value" nameKey="name" innerRadius={52} outerRadius={82} paddingAngle={3}>{parts.map((x) => <Cell key={x.name} fill={x.color} />)}</Pie><Tooltip {...tip} /><Legend /></PieChart>
          </ResponsiveContainer>
        </Card>
        <Card title="Revenu mensuel selon les hectares vendus">
          <ResponsiveContainer width="100%" height={210}>
            <BarChart data={grille}><CartesianGrid strokeDasharray="3 3" stroke="#eef2f0" /><XAxis dataKey="ha" unit=" ha" /><YAxis tickFormatter={compact} /><Tooltip {...tip} />
              <Bar dataKey="Revenu" radius={[6, 6, 0, 0]}>{grille.map((g) => <Cell key={g.ha} fill={g.ha === Math.round(r.haTotal / 5) * 5 ? GOLD : GREEN} />)}</Bar></BarChart>
          </ResponsiveContainer>
        </Card>
      </div>
    </div>
  );
}

function Technique({ p }: { p: RemunerationParams }) {
  const [v, setV] = useState({ i: 20, a1: 25, a2: 10, a3: 5, ha: 50, t: 96 });
  const set = (k: keyof typeof v) => (x: number) => setV((o) => ({ ...o, [k]: x }));
  const r = E.simulerTechnique(p, { interventions: v.i, haVisitesAn1: v.a1, haVisitesAn2: v.a2, haVisitesAn3: v.a3, haSuivisAnnee: v.ha, tauxReussite: v.t / 100 });
  const s3 = E.visitesSur3Ans(p, v.ha);
  const data = [{ an: "Année 1", Visites: s3.an1 }, { an: "Année 2", Visites: s3.an2 }, { an: "Année 3 et +", Visites: s3.an3 }];
  return (
    <div className="grid gap-4 lg:grid-cols-[1fr_1.15fr]">
      <Card title="Activité">
        <div className="mb-3 rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-[11px] leading-relaxed text-emerald-950">
          <p><strong>Intervention complète :</strong> {fcfa(p.tarifIntervention)} par cycle validé, du défrichage et du nettoyage jusqu’à la mise en terre achevée. Les tâches isolées ne sont pas rémunérées séparément.</p>
          <p className="mt-1"><strong>Visites :</strong> {fcfa(p.tarifVisiteHa.an1)} / {fcfa(p.tarifVisiteHa.an2)} / {fcfa(p.tarifVisiteHa.an3)} FCFA par ha et par mois (12 premiers mois / année 2 / année 3 et suivantes). Chaque visite doit être réalisée et son compte rendu validé.</p>
          <p className="mt-1"><strong>Bonus annuel :</strong> {p.paliersReussite.map(x => pct(x.tauxMin) + " : " + fcfa(x.bonusParTranche)).join(" · ")} par tranche complète de {p.trancheHaBonus} ha suivis, taux évalué au 12e mois.</p>
        </div>
        <div className="grid gap-3 sm:grid-cols-2">
          <Num label="Cycles complets de mise en terre validés" value={v.i} onChange={set("i")} unit="" max={100} />
          <Num label="Ha visités — année 1" value={v.a1} onChange={set("a1")} unit="ha" max={200} />
          <Num label="Ha visités — année 2" value={v.a2} onChange={set("a2")} unit="ha" max={200} />
          <Num label="Ha visités — année 3 et +" value={v.a3} onChange={set("a3")} unit="ha" max={200} />
          <Num label="Ha suivis sur l'année" value={v.ha} onChange={set("ha")} unit="ha" max={500} />
          <Num label="Taux de réussite 12e mois" value={v.t} onChange={set("t")} unit="%" max={100} />
        </div>
      </Card>
      <div className="space-y-4">
        <Tile dark label="Rémunération estimée du mois" value={fcfa(r.totalMensuel)} sub={`Interventions ${fcfa(r.interventions)} · Visites ${fcfa(r.visites)}`} />
        <Tile label="Bonus annuel de réussite" value={fcfa(r.bonusAnnuel)} sub={`${Math.floor(v.ha / p.trancheHaBonus)} tranche(s) de ${p.trancheHaBonus} ha`} />
        <Card title="Visites sur 3 ans">
          <ResponsiveContainer width="100%" height={220}>
            <BarChart data={data}><CartesianGrid strokeDasharray="3 3" stroke="#eef2f0" /><XAxis dataKey="an" /><YAxis tickFormatter={compact} /><Tooltip {...tip} /><Bar dataKey="Visites" fill={GREEN} radius={[6, 6, 0, 0]} /></BarChart>
          </ResponsiveContainer>
        </Card>
      </div>
    </div>
  );
}

function Foncier({ p }: { p: RemunerationParams }) {
  const [ha, setHa] = useState(60);
  const r = E.simulerFoncier(p, ha);
  const data = [{ name: "Par hectare", value: r.parHa, color: GREEN }, { name: "Bonus de tranche", value: r.bonus, color: GOLD }];
  return (
    <div className="grid gap-4 lg:grid-cols-[1fr_1.15fr]">
      <Card title="Activité">
        <div className="mb-3 rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-[11px] leading-relaxed text-emerald-950">{fcfa(p.foncierParHa)} FCFA par hectare mobilisé + {fcfa(p.foncierBonusTranche)} FCFA par tranche complète de {p.foncierTrancheHa} hectares.</div>
        <Num label="Hectares mobilisés" value={ha} onChange={setHa} unit="ha" max={300} />
      </Card>
      <div className="space-y-4">
        <Tile dark label="Rémunération estimée" value={fcfa(r.total)} sub={`${r.tranches} tranche(s) complète(s) de ${p.foncierTrancheHa} ha`} />
        <Card title="Détail">
          <ResponsiveContainer width="100%" height={220}>
            <PieChart><Pie data={data} dataKey="value" nameKey="name" innerRadius={55} outerRadius={85} paddingAngle={3}>{data.map((x) => <Cell key={x.name} fill={x.color} />)}</Pie><Tooltip {...tip} /><Legend /></PieChart>
          </ResponsiveContainer>
        </Card>
      </div>
    </div>
  );
}

/* ——— page ——— */
export default function RemunerationPage() {
  const { profile } = useParams<{ profile?: string }>();
  const nav = useNavigate();
  const { params, loading, promotion, offerPrices } = useRemunerationParams();
  const current: Profile | "overview" = PROFILES.some((x) => x.id === profile) ? (profile as Profile) : "overview";
  return (
    <main className="min-h-screen bg-[#f3f7f4] text-slate-800">
      <header className="border-b border-slate-200/80 bg-white/95 backdrop-blur">
        <div className="mx-auto flex max-w-7xl items-center justify-between gap-4 px-4 py-3 sm:px-6">
          <a href="/remuneration" aria-label="AgriCapital"><img src={logo} alt="AgriCapital" className="h-11 w-auto max-w-[180px] object-contain" /></a>
          <a href="/login" className="rounded-full border border-[#00643C]/20 px-4 py-2 text-xs font-bold text-[#00643C] hover:bg-[#00643C]/5 sm:text-sm">Espace équipe <ArrowRight className="ml-1 inline h-3.5 w-3.5" /></a>
        </div>
      </header>
      {promotion && <div role="status" className="border-b border-[#B7C8BE] bg-[#176B45]/10 px-4 py-2 text-center text-xs font-semibold text-[#123c27] sm:text-sm">Promotion en cours : {promotion.nom} · pourcentages de commission −{promotion.pourcentage} %{promotion.dateFin ? ` jusqu’au ${promotion.dateFin.split("-").reverse().join("/")}` : ""} · le fixe par hectare ne change pas</div>}
      <div className="mx-auto max-w-7xl min-w-0 space-y-4 px-3 py-4 sm:px-6 sm:py-6">
        <div className="min-w-0"><h1 className="truncate text-lg font-black text-[#123c27] sm:text-2xl">Plan de rémunération AgriCapital</h1><p className="mt-1 text-xs leading-relaxed text-slate-500">Barèmes commerciaux, techniques et fonciers — simulateur indicatif fondé sur les paramètres actifs.</p></div>
        <nav className="flex gap-2 overflow-x-auto pb-1" aria-label="Profils">
          {[{ id: "overview", label: "Vue d'ensemble", Icon: LayoutDashboard }, ...PROFILES].map(({ id, label, Icon }) => {
            const on = current === id;
            return (
              <button key={id} type="button" aria-pressed={on} onClick={() => nav(id === "overview" ? "/remuneration" : `/remuneration/${id}`)}
                className={`flex shrink-0 items-center gap-2 rounded-full border px-4 py-2 text-sm font-bold transition ${on ? "border-[#00643C] bg-[#00643C] text-white shadow" : "border-slate-200 bg-white text-slate-600 hover:border-emerald-300"}`}>
                <Icon className="h-4 w-4" />{label}
              </button>
            );
          })}
        </nav>
        {loading ? <div className="rounded-2xl border border-slate-200 bg-white py-16 text-center text-sm text-slate-500">Chargement…</div> : (
          <>
            {current === "overview" && <Overview p={params} offerPrices={offerPrices} />}
            {current === "commercial" && <Commercial p={params} />}
            {current === "technique" && <Technique p={params} />}
            {current === "foncier" && <Foncier p={params} />}
          </>
        )}
      </div>
    </main>
  );
}
