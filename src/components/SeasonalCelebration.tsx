import { useEffect, useRef, useState } from "react";
import { useLocation } from "react-router-dom";
import { Gift, Move, Sparkles, X, Volume2 } from "lucide-react";
import newYearMusic from "@/assets/AgriCapital - Investir la terre..mp3";
import brandLogo from "@/assets/logo-agricapital-v2.png";
import { useAuth } from "@/hooks/useAuth";
import { ROLES } from "@/lib/roles";
import "./seasonal-celebration.css";

type Celebration = {
  id: string;
  title: string;
  message: string;
  month: number;
  day: number;
};

type ActiveCelebration = Celebration & { year: number; dateKey: string; startsAt: number; endsAt: number; theme: string };

const fixedCelebrations: Celebration[] = [
  { id: "new-year", title: "Bonne année", message: "Toute l’équipe AgriCapital vous adresse ses meilleurs vœux de santé, de réussite et de prospérité. Que cette nouvelle année soit porteuse de projets solides et de belles réalisations.", month: 1, day: 1 },
  { id: "valentines-day", title: "Bonne Saint-Valentin", message: "En cette journée dédiée à l’amour et à l’affection, AgriCapital vous souhaite de beaux moments de partage avec ceux qui comptent.", month: 2, day: 14 },
  { id: "womens-day", title: "Journée internationale des droits des femmes", message: "À toutes les femmes qui entreprennent, construisent, transmettent et font avancer nos communautés : honneur à votre courage et à votre contribution.", month: 3, day: 8 },
  { id: "labour-day", title: "Bonne fête du Travail", message: "Nous célébrons le travail, le savoir-faire et l’engagement de toutes celles et ceux qui bâtissent l’avenir chaque jour. Bonne fête du Travail !", month: 5, day: 1 },
  { id: "africa-day", title: "Bonne Journée de l’Afrique", message: "Célébrons la richesse de notre continent, ses talents, ses cultures et son immense potentiel. Ensemble, cultivons l’avenir de l’Afrique.", month: 5, day: 25 },
  { id: "environment-day", title: "Journée mondiale de l’environnement", message: "Protéger la terre, préserver les ressources et transmettre un environnement durable : chaque geste compte pour les générations futures.", month: 6, day: 5 },
  { id: "childrens-day", title: "Journée de l’enfant africain", message: "Chaque enfant mérite de grandir, d’apprendre et de rêver dans un environnement sûr et plein d’opportunités. Pensons à leur avenir.", month: 6, day: 16 },
  { id: "music-day", title: "Bonne fête de la Musique", message: "La musique rassemble, inspire et fait vivre nos cultures. AgriCapital souhaite une belle fête de la Musique à tous les artistes et mélomanes.", month: 6, day: 21 },
  { id: "independence-day", title: "Bonne fête de l’Indépendance", message: "En ce 7 août, célébrons la Côte d’Ivoire, son histoire, son unité et son avenir. Bonne fête nationale à toutes et à tous !", month: 8, day: 7 },
  { id: "assumption", title: "Bonne fête de l’Assomption", message: "AgriCapital souhaite une belle fête de l’Assomption à toutes celles et ceux qui la célèbrent.", month: 8, day: 15 },
  { id: "halloween", title: "Bonne fête d’Halloween", message: "Une petite pensée festive pour cette journée pleine de créativité, de partage et de sourires. Belle célébration à tous !", month: 10, day: 31 },
  { id: "all-saints", title: "Bonne fête de la Toussaint", message: "En cette journée de la Toussaint, AgriCapital adresse ses pensées respectueuses à toutes les familles qui se recueillent et honorent la mémoire de leurs proches.", month: 11, day: 1 },
  { id: "peace-day", title: "Journée nationale de la Paix", message: "La paix se construit chaque jour par le respect, le dialogue et la solidarité. Cultivons ensemble un avenir de paix en Côte d’Ivoire.", month: 11, day: 15 },
  { id: "christmas", title: "Joyeux Noël", message: "Que cette fête apporte paix, joie et espérance à vos familles. Toute l’équipe AgriCapital vous souhaite un merveilleux Noël.", month: 12, day: 25 },
];

const utcDate = (year: number, month: number, day: number) => new Date(Date.UTC(year, month - 1, day));
const dateKey = (date: Date) => date.toISOString().slice(0, 10);
const addDays = (date: Date, amount: number) => {
  const result = new Date(date);
  result.setUTCDate(result.getUTCDate() + amount);
  return result;
};

function easterSunday(year: number) {
  const a = year % 19, b = Math.floor(year / 100), c = year % 100;
  const d = Math.floor(b / 4), e = b % 4, f = Math.floor((b + 8) / 25);
  const g = Math.floor((b - f + 1) / 3), h = (19 * a + b - d - g + 15) % 30;
  const i = Math.floor(c / 4), k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const month = Math.floor((h + l - 7 * m + 114) / 31);
  return utcDate(year, month, ((h + l - 7 * m + 114) % 31) + 1);
}

function nthWeekdayOfMonth(year: number, month: number, weekday: number, occurrence: number) {
  const first = utcDate(year, month, 1);
  return utcDate(year, month, 1 + ((weekday - first.getUTCDay() + 7) % 7) + (occurrence - 1) * 7);
}

function lastSundayOfMay(year: number) {
  const last = utcDate(year, 6, 0);
  return utcDate(year, 5, last.getUTCDay() === 0 ? last.getUTCDate() : last.getUTCDate() - last.getUTCDay());
}

let hijriFormatter: Intl.DateTimeFormat | null | undefined;
function islamicDateForGregorian(date: Date) {
  try {
    if (hijriFormatter === undefined) {
      hijriFormatter = new Intl.DateTimeFormat("en-u-ca-islamic-umalqura", { timeZone: "Africa/Abidjan", month: "numeric", day: "numeric" });
    }
    if (!hijriFormatter) return null;
    const parts = hijriFormatter.formatToParts(date);
    const values = Object.fromEntries(parts.map(part => [part.type, part.value]));
    return { month: Number(values.month), day: Number(values.day) };
  } catch { hijriFormatter = null; return null; }
}

function getCurrentAbidjanDate() {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Abidjan", year: "numeric", month: "2-digit", day: "2-digit",
  }).formatToParts(new Date());
  const values = Object.fromEntries(parts.map(part => [part.type, part.value]));
  return { year: Number(values.year), month: Number(values.month), day: Number(values.day) };
}


const hijriCache = new Map<string, Date | null>();

function getScheduledCampaign(now = new Date()): ActiveCelebration | null {
 const p=Object.fromEntries(new Intl.DateTimeFormat("en-CA",{timeZone:"Africa/Abidjan",year:"numeric"}).formatToParts(now).map(x=>[x.type,x.value]));
 const y=Number(p.year),ms=now.getTime(),list:(ActiveCelebration&{priority:number})[]=[];
 const at=(d:Date,h:number,m=0,end=false)=>new Date(Date.UTC(d.getUTCFullYear(),d.getUTCMonth(),d.getUTCDate(),h,m,end?59:0,end?999:0));
 const add=(id:string,title:string,message:string,start:Date,finish:Date,theme:string,priority:number)=>list.push({id,title,message,month:start.getUTCMonth()+1,day:start.getUTCDate(),year:start.getUTCFullYear(),dateKey:dateKey(start),startsAt:start.getTime(),endsAt:finish.getTime(),theme,priority} as ActiveCelebration&{priority:number});
 const day=(d:Date,id:string,title:string,message:string)=>add(id,title,message,at(d,1),at(d,23,59,true),"standard",10);
 const hijri=(yr:number,mo:number,dy:number)=>{const k=yr+"-"+mo+"-"+dy;if(hijriCache.has(k))return hijriCache.get(k)??null;let found:Date|null=null;for(let d=utcDate(yr,1,1);d<=utcDate(yr,12,31);d=addDays(d,1)){const h=islamicDateForGregorian(d);if(h?.month===mo&&h.day===dy){found=d;break;}}hijriCache.set(k,found);return found;};
 for(let yr=y-1;yr<=y+1;yr++){
  add("christmas","Joyeux Noël","Que cette fête apporte paix, joie et espérance à vos familles. Toute l’équipe AgriCapital vous souhaite un merveilleux Noël.",at(utcDate(yr,12,21),1),at(utcDate(yr,12,25),23,59,true),"christmas",110);
  add("new-year-announcement","Cap sur la nouvelle année","Une nouvelle année se prépare. AgriCapital vous remercie pour votre confiance et vous souhaite de beaux projets, de belles réussites et un avenir prospère.",at(utcDate(yr,12,26),1),at(utcDate(yr,12,31),23,59,true),"new-year",110);
  add("new-year-experience","Bonne année","",at(utcDate(yr,1,1),0),at(utcDate(yr,1,10),23,59,true),"new-year",115);
  for(const e of fixedCelebrations)if(e.id!=="christmas"&&e.id!=="new-year")day(utcDate(yr,e.month,e.day),e.id,e.title,e.message);
  const easter=easterSunday(yr);
  add("christian-lent","Bon temps de Carême","Que ce temps de Carême soit pour chacun un chemin de paix, de partage, de prière et de solidarité. AgriCapital adresse ses pensées à toutes celles et ceux qui l’observent.",at(addDays(easter,-46),1),at(addDays(easter,-2),23,59,true),"christian-lent",100);
  add("easter","Joyeuses fêtes de Pâques","Que Pâques soit pour chacun un temps d’espérance, de paix et de renouveau. Toute l’équipe AgriCapital vous souhaite de belles fêtes.",at(addDays(easter,-1),1),at(addDays(easter,1),23,59,true),"easter",105);
  const movable=[{id:"good-friday",title:"Vendredi saint",message:"En cette journée de recueillement, AgriCapital adresse ses pensées respectueuses à toutes les personnes qui observent cette célébration.",offset:-2},{id:"ascension",title:"Bonne fête de l’Ascension",message:"AgriCapital souhaite une belle fête de l’Ascension à toutes celles et ceux qui la célèbrent.",offset:39},{id:"pentecost",title:"Bonne fête de Pentecôte",message:"Que cette fête soit un moment de paix, de fraternité et de renouveau. Bonne Pentecôte à toutes et à tous.",offset:49},{id:"whit-monday",title:"Bon lundi de Pentecôte",message:"AgriCapital vous souhaite un agréable lundi de Pentecôte, dans la paix et le partage.",offset:50}];
  for(const e of movable)day(addDays(easter,e.offset),e.id,e.title,e.message);
  const md=lastSundayOfMay(yr);day(md,"mothers-day","Bonne fête des Mères","À toutes les mamans, celles qui donnent la vie, accompagnent, éduquent et transmettent : AgriCapital vous célèbre et vous souhaite une merveilleuse fête des Mères.");
  const fd=nthWeekdayOfMonth(yr,6,0,3);day(fd,"fathers-day","Bonne fête des Pères","À tous les papas, pour leur présence, leurs efforts et les valeurs qu’ils transmettent : AgriCapital vous souhaite une très belle fête des Pères.");
  const rs=hijri(yr,9,1),ss=hijri(yr,10,1);
  if(rs&&ss){
   add("ramadan","Ramadan Moubarak","En ce mois béni de Ramadan, AgriCapital souhaite à toute la communauté musulmane un temps de foi, de patience, de solidarité et de paix. Que ce mois de jeûne et de partage apporte bénédictions et sérénité à chaque famille.",at(rs,1),at(addDays(ss,-1),23,59,true),"ramadan",120);
   add("eid-al-fitr","Bonne fête de l’Aïd el-Fitr","À l’occasion de l’Aïd el-Fitr, AgriCapital souhaite une excellente fête à toute la communauté musulmane. Paix, partage et fraternité à toutes les familles.",at(addDays(ss,-1),1),at(addDays(ss,1),23,59,true),"eid",130);
  }
  const tab=hijri(yr,12,10);if(tab)add("eid-al-adha","Bonne fête de la Tabaski","À l’occasion de la Tabaski, AgriCapital adresse ses meilleurs vœux de paix, de partage et de solidarité à toute la communauté musulmane.",at(addDays(tab,-1),1),at(addDays(tab,1),23,59,true),"eid",130);
  const iy=hijri(yr,1,1);if(iy)day(iy,"islamic-new-year","Bonne année musulmane","À l’occasion de la nouvelle année hégirienne, AgriCapital adresse ses meilleurs vœux de paix, de santé et de bénédictions à toute la communauté musulmane.");
  const ma=hijri(yr,3,12);if(ma)day(addDays(ma,1),"maouloud","Bonne célébration du Maouloud","En cette journée de commémoration du Maouloud, AgriCapital adresse ses pensées respectueuses et ses vœux de paix à toute la communauté musulmane.");
 }
 return list.filter(e=>ms>=e.startsAt&&ms<=e.endsAt).sort((a,b)=>b.priority-a.priority)[0]??null;
}

const STORAGE_PREFIX = "agricapital-crm-seasonal-";
function wasShown(key: string) {
  try { return window.localStorage.getItem(key) === "1"; } catch { return false; }
}
function markShown(key: string) {
  try { window.localStorage.setItem(key, "1"); } catch { /* Le CRM reste utilisable sans stockage. */ }
}

// Le message ne s'affiche jamais pendant un appel, une réunion, une connexion ou une page publique.
const QUIET_ROUTES = ["/login", "/reunion", "/rejoindre-reunion", "/visio", "/forgot-password", "/reset-password", "/change-password-required", "/account-request", "/remuneration", "/mes-contrats", "/verify", "/client", "/leads/public", "/document-partage", "/verification-contrat"];
const isQuietRoute = (path: string) => path === "/" || QUIET_ROUTES.some(r => path === r || path.startsWith(r + "/"));

type NewYearPhase = "counting" | "fireworks" | "wishes";

const NewYearExperience = ({ year, onClose }: { year: number; onClose: () => void }) => {
  const [phase, setPhase] = useState<NewYearPhase>("counting");
  const decadeStart = Math.floor((year - 1) / 10) * 10 + 1;
  const [displayYear, setDisplayYear] = useState(decadeStart);
  const [soundBlocked, setSoundBlocked] = useState(false);
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const playArrivalMusic = () => {
    const audio = audioRef.current;
    if (!audio) return;
    audio.currentTime = 0;
    audio.volume = 0.72;
    void audio.play().then(() => setSoundBlocked(false)).catch(() => setSoundBlocked(true));
  };
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  useEffect(() => {
    if (phase !== "counting") return;
    if (decadeStart === year) {
      setDisplayYear(year);
      setPhase("fireworks");
      playArrivalMusic();
      return;
    }
    let step = 0;
    const totalSteps = year - decadeStart;
    const interval = window.setInterval(() => {
      step += 1;
      setDisplayYear(Math.min(year, decadeStart + step));
      if (step >= totalSteps) window.clearInterval(interval);
    }, 3000 / totalSteps);
    const finish = window.setTimeout(() => {
      window.clearInterval(interval);
      setDisplayYear(year);
      setPhase("fireworks");
      playArrivalMusic();
    }, 3000);
    return () => { window.clearInterval(interval); window.clearTimeout(finish); };
  }, [phase, year, decadeStart]);

  useEffect(() => {
    if (phase !== "fireworks") return;
    const canvas = canvasRef.current;
    const context = canvas?.getContext("2d");
    if (!canvas || !context) {
      const fallback = window.setTimeout(() => setPhase("wishes"), 5000);
      return () => window.clearTimeout(fallback);
    }
    type Particle = { x: number; y: number; vx: number; vy: number; life: number; maxLife: number; color: string; size: number };
    const particles: Particle[] = [];
    const colors = ["#036E35", "#D5B15C", "#FFFFFF", "#9ED9B4", "#F2D58A"];
    let frame = 0;
    let pixelRatio = 1;
    let lastBurst = 0;
    let running = true;
    const resize = () => {
      const rect = canvas.getBoundingClientRect();
      pixelRatio = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = Math.max(1, Math.floor(rect.width * pixelRatio));
      canvas.height = Math.max(1, Math.floor(rect.height * pixelRatio));
      context.setTransform(pixelRatio, 0, 0, pixelRatio, 0, 0);
    };
    const burst = () => {
      const rect = canvas.getBoundingClientRect();
      const x = rect.width * (0.16 + Math.random() * 0.68);
      const y = rect.height * (0.12 + Math.random() * 0.42);
      const color = colors[Math.floor(Math.random() * colors.length)];
      const count = 34 + Math.floor(Math.random() * 24);
      for (let i = 0; i < count; i += 1) {
        const angle = (Math.PI * 2 * i) / count;
        const speed = 1.1 + Math.random() * 3.1;
        particles.push({ x, y, vx: Math.cos(angle) * speed, vy: Math.sin(angle) * speed, life: 0, maxLife: 48 + Math.random() * 32, color, size: 1 + Math.random() * 2.1 });
      }
    };
    const draw = (time: number) => {
      if (!running) return;
      const rect = canvas.getBoundingClientRect();
      context.setTransform(1, 0, 0, 1, 0, 0);
      context.clearRect(0, 0, canvas.width, canvas.height);
      context.setTransform(pixelRatio, 0, 0, pixelRatio, 0, 0);
      if (time - lastBurst > 390) { burst(); lastBurst = time; }
      for (let i = particles.length - 1; i >= 0; i -= 1) {
        const particle = particles[i];
        particle.life += 1;
        particle.x += particle.vx;
        particle.y += particle.vy;
        particle.vy += 0.018;
        context.globalAlpha = Math.max(0, 1 - particle.life / particle.maxLife);
        context.fillStyle = particle.color;
        context.shadowBlur = 12;
        context.shadowColor = particle.color;
        context.fillRect(particle.x, particle.y, particle.size, particle.size);
        if (particle.life >= particle.maxLife) particles.splice(i, 1);
      }
      context.globalAlpha = 1;
      context.shadowBlur = 0;
      frame = window.requestAnimationFrame(draw);
    };
    resize();
    window.addEventListener("resize", resize);
    frame = window.requestAnimationFrame(draw);
    const finish = window.setTimeout(() => setPhase("wishes"), 5000);
    return () => {
      running = false;
      window.cancelAnimationFrame(frame);
      window.clearTimeout(finish);
      window.removeEventListener("resize", resize);
    };
  }, [phase]);

  return (
    <div className={"new-year-experience phase-" + phase}>
      <audio ref={audioRef} src={newYearMusic} preload="auto" />
      <div className="new-year-glow" aria-hidden="true" />
      {phase === "fireworks" && <canvas ref={canvasRef} className="new-year-fireworks" aria-hidden="true" /> }
      <button type="button" className="new-year-close" onClick={onClose} aria-label="Fermer la célébration"><X size={19} /></button>
      <div className="new-year-brand"><img src={brandLogo} alt="AgriCapital" /></div>
      {phase === "counting" && (
        <div className="new-year-count">
          <p>UNE NOUVELLE PAGE S’ÉCRIT</p>
          <strong key={displayYear}>{String(displayYear).split("").map((digit, index, digits) => <span key={index} className={displayYear === year && index === digits.length - 1 ? "new-year-count-digit is-celebrated" : "new-year-count-digit"}>{digit}</span>)}</strong>
          <span>Chaque année construit l’avenir.</span>
        </div>
      )}
      {phase === "fireworks" && (
        <div className="new-year-arrival">
          <span>ENSEMBLE, CAP SUR L’AVENIR</span>
          <strong>{String(year).split("").map((digit, index, digits) => <span key={index} className={index === digits.length - 1 ? "new-year-count-digit is-celebrated" : "new-year-count-digit"}>{digit}</span>)}</strong>
          <i>Bonne année !</i>
          {soundBlocked && <button type="button" className="new-year-sound" onClick={playArrivalMusic}><Volume2 size={16} /> Activer la musique</button>}
        </div>
      )}
      {phase === "wishes" && (
        <div className="new-year-wishes">
          <span className="new-year-eyebrow">AGRICAPITAL · NOS VŒUX</span>
          <h2>Bonne et heureuse année <em>{String(year).split("").map((digit, index, digits) => <span key={index} className={index === digits.length - 1 ? "new-year-count-digit is-celebrated" : "new-year-count-digit"}>{digit}</span>)}</em></h2>
          <div className="new-year-divider"><span>✦</span></div>
          <p className="new-year-lead">Une nouvelle année s’ouvre. De nouvelles terres à valoriser, des projets à faire grandir et de belles réussites à construire ensemble.</p>
          <p className="new-year-copy">Merci de faire partie de l’aventure AgriCapital. Que cette année vous apporte santé, sérénité, prospérité et accomplissement, à vous et à ceux qui vous sont chers.</p>
          <p className="new-year-signature">AgriCapital vous souhaite une année fertile en réussites.</p>
          <button type="button" className="new-year-continue" onClick={onClose}>Entrer dans la nouvelle année <span>→</span></button>
          {soundBlocked && <button type="button" className="new-year-sound" onClick={playArrivalMusic}><Volume2 size={16} /> Activer la musique</button>}
          <small>INVESTIR LA TERRE. CULTIVER L’AVENIR.</small>
        </div>
      )}
    </div>
  );
};
const SeasonalCelebration = () => {
  const { user, loading, userRoles } = useAuth();
  const location = useLocation();
  const [campaign, setCampaign] = useState<ActiveCelebration | null>(null);
  const [open, setOpen] = useState(false);
  const [position, setPosition] = useState<{ left: number; top: number } | null>(null);
  const drag = useRef<{ id: number; x: number; y: number; left: number; top: number; moved: boolean } | null>(null);
  const suppressClick = useRef(false);
  const quiet = isQuietRoute(location.pathname);

  useEffect(() => {
    if (loading || !user?.id) {
      setCampaign(null);
      setOpen(false);
      setPosition(null);
      return;
    }
    const idle = (window as any).requestIdleCallback as undefined | ((cb: () => void, o?: { timeout: number }) => number);
    let cancelled = false;
    const run = () => {
      if (cancelled) return;
      const today = getCurrentAbidjanDate();
      const isPdg = userRoles.some((role) => role.trim().toLowerCase() === ROLES.PDG);
      const previewYear = today.year + 1;
      const previewKey = STORAGE_PREFIX + previewYear + "-new-year-preview-v10";
      if (isPdg && today.month === 12 && !wasShown(previewKey)) {
        setCampaign({
          id: "new-year-preview",
          title: "Bonne année " + previewYear,
          message: "",
          month: 1,
          day: 1,
          year: previewYear,
          dateKey: previewYear + "-01-01",
          startsAt: Date.now(),
          endsAt: Date.UTC(previewYear, 0, 10, 23, 59, 59, 999),
          theme: "new-year",
        });
      } else {
        setCampaign(getScheduledCampaign());
      }
    };
    const handle = idle ? idle(run, { timeout: 4000 }) : window.setTimeout(run, 1200);
    return () => {
      cancelled = true;
      if (!idle) window.clearTimeout(handle);
    };
  }, [user?.id, userRoles, loading]);

  const key = campaign ? STORAGE_PREFIX + campaign.year + "-" + campaign.id + (campaign.id === "new-year-preview" ? "-v10" : "-v9") : "";
  const isNewYearExperience = campaign?.id === "new-year-experience" || campaign?.id === "new-year-preview";

  useEffect(() => {
    if (!campaign || quiet || !key || wasShown(key)) {
      setOpen(false);
      return;
    }
    const timer = window.setTimeout(() => {
      if (document.visibilityState === "visible") setOpen(true);
    }, 5000);
    return () => window.clearTimeout(timer);
  }, [campaign, quiet, key]);

  useEffect(() => {
    if (!open) return;
    const timer = window.setTimeout(() => {
      if (key) markShown(key);
      setOpen(false);
      if (campaign?.id === "new-year-preview") setCampaign(null);
    }, isNewYearExperience ? 45000 : 15000);
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        if (key) markShown(key);
        setOpen(false);
        if (campaign?.id === "new-year-preview") setCampaign(null);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => {
      window.clearTimeout(timer);
      window.removeEventListener("keydown", onKeyDown);
    };
  }, [open, key, isNewYearExperience, campaign?.id]);

  const close = () => {
    if (key) markShown(key);
    setOpen(false);
    if (campaign?.id === "new-year-preview") setCampaign(null);
  };

  const onDragStart = (event: React.PointerEvent<HTMLButtonElement>) => {
    if (event.button !== 0 && event.pointerType !== "touch") return;
    const rect = event.currentTarget.getBoundingClientRect();
    drag.current = { id: event.pointerId, x: event.clientX, y: event.clientY, left: rect.left, top: rect.top, moved: false };
    event.currentTarget.setPointerCapture(event.pointerId);
  };

  const onDragMove = (event: React.PointerEvent<HTMLButtonElement>) => {
    const active = drag.current;
    if (!active || active.id !== event.pointerId) return;
    const dx = event.clientX - active.x;
    const dy = event.clientY - active.y;
    if (Math.abs(dx) + Math.abs(dy) > 5) active.moved = true;
    if (!active.moved) return;
    const rect = event.currentTarget.getBoundingClientRect();
    setPosition({
      left: Math.max(8, Math.min(window.innerWidth - rect.width - 8, active.left + dx)),
      top: Math.max(8, Math.min(window.innerHeight - rect.height - 8, active.top + dy)),
    });
  };

  const onDragEnd = (event: React.PointerEvent<HTMLButtonElement>) => {
    const active = drag.current;
    if (!active || active.id !== event.pointerId) return;
    if (active.moved) {
      suppressClick.current = true;
      window.setTimeout(() => { suppressClick.current = false; }, 0);
    }
    drag.current = null;
  };

  if (!campaign || !user?.id || quiet) return null;

  return (
    <>
      {!open && (
        <button
          type="button"
          className="seasonal-launcher"
          style={position ? { left: position.left, top: position.top, right: "auto", bottom: "auto" } : undefined}
          onClick={() => { if (!suppressClick.current) setOpen(true); }}
          onPointerDown={onDragStart}
          onPointerMove={onDragMove}
          onPointerUp={onDragEnd}
          onPointerCancel={onDragEnd}
          aria-label={"Déplacer ou afficher le message : " + campaign.title}
          title="Faire glisser pour déplacer · Toucher pour ouvrir"
        >
          <span className="seasonal-launcher-icon"><Gift size={17} /></span>
          <span>{campaign.title}</span>
          <Move size={13} className="seasonal-launcher-move" />
          <Sparkles size={14} className="seasonal-launcher-sparkle" />
        </button>
      )}
      {open && (
        <div className="seasonal-overlay" role="presentation" onMouseDown={event => { if (event.target === event.currentTarget) close(); }}>
          <section className={isNewYearExperience ? "seasonal-card seasonal-card-new-year" : "seasonal-card"} data-theme={campaign.theme} role="dialog" aria-modal="true" aria-label={campaign.title}>
            {isNewYearExperience ? (
              <NewYearExperience year={campaign.year} onClose={close} />
            ) : (
              <>
                <button type="button" className="seasonal-close" onClick={close} aria-label="Fermer"><X size={19} /></button>
                <video className="seasonal-video" autoPlay muted loop playsInline preload="metadata" aria-hidden="true">
                  <source src="/505006117_1797931391123254.mp4" type="video/mp4" />
                </video>
                <div className="seasonal-video-shade" aria-hidden="true" />
                <div className="seasonal-decoration" aria-hidden="true">
                  {["✦", "✧", "✦", "✧"].map((symbol, index) => (
                    <span key={index} style={{ "--ornament-index": index } as React.CSSProperties}>{symbol}</span>
                  ))}
                </div>
                <div className="seasonal-brand"><img src="/images/Logo  AgriCapital -360°.png" alt="AgriCapital" /></div>
                <p className="seasonal-kicker">AGRICAPITAL · CÉLÉBRONS ENSEMBLE</p>
                <h2 id="seasonal-title">{campaign.title}</h2>
                <div className="seasonal-rule" />
                <p className="seasonal-message">{campaign.message}</p>
                <p className="seasonal-signature">Investir la terre. Cultiver l’avenir.</p>
                <button type="button" className="seasonal-continue" onClick={close}>Continuer</button>
              </>
            )}
          </section>
        </div>
      )}
    </>
  );
};
export default SeasonalCelebration;
