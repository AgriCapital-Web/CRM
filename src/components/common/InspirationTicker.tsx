import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";

type Message={id:string;category:string;content:string;attribution:string;source_reference:string|null;source_url:string|null;content_kind:string;is_verified:boolean;starts_at:string|null;ends_at:string|null;pinned_until:string|null};
const FALLBACK:Message[]=[
{id:"editorial-01",category:"Vision",content:"La terre ne se valorise pas par les discours, mais par une vision claire, des décisions responsables et un travail suivi.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-02",category:"Discipline",content:"Les grandes réalisations agricoles se construisent dans la durée : chaque étape bien exécutée prépare la suivante.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-03",category:"Patrimoine",content:"Un patrimoine agricole solide commence par une terre comprise, un projet structuré et une gestion rigoureuse.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-04",category:"Leadership",content:"Diriger, c’est donner une direction, tenir ses engagements et faire grandir les femmes et les hommes qui portent le projet.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-05",category:"Agriculture",content:"La patience du planteur n’est pas de l’inaction : elle se traduit chaque jour par l’entretien, l’observation et la constance.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-06",category:"Vision",content:"Nous voulons faire de la terre une opportunité structurée, productive et transmissible aux générations qui viennent.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-07",category:"Exécution",content:"Une ambition prend de la valeur lorsque les objectifs deviennent des actions mesurables sur le terrain.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-08",category:"Responsabilité",content:"Développer un actif agricole, c’est respecter la terre, les engagements pris et les personnes qui lui confient leur confiance.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-09",category:"Persévérance",content:"Les résultats durables naissent rarement d’un seul grand geste ; ils sont le fruit de petites actions répétées avec exigence.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-10",category:"Entrepreneuriat",content:"Entreprendre, c’est transformer une conviction en méthode, une méthode en équipe et une équipe en réalisations concrètes.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-11",category:"Foncier",content:"La valeur d’un terrain se révèle pleinement lorsque sa situation est maîtrisée et que son potentiel devient un projet réalisable.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-12",category:"Avenir",content:"Cultiver l’avenir exige de penser au-delà de la saison : anticiper, protéger les ressources et préparer la relève.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-13",category:"Patrimoine",content:"La terre prend toute sa valeur lorsque sa maîtrise foncière, son potentiel agronomique et son exploitation avancent ensemble.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-14",category:"Vision",content:"Notre ambition est de contribuer à faire émerger des plantations professionnelles, suivies et capables de traverser les générations.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-15",category:"Entrepreneuriat",content:"Une entreprise ne grandit pas seulement par ses idées : elle grandit par la qualité de son exécution et la confiance qu’elle construit.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-16",category:"Leadership",content:"Le leadership commence par l’exemple : respecter la parole donnée, décider avec discernement et assumer ses responsabilités.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-17",category:"Agriculture",content:"Dans une plantation, chaque opération compte : préparer, planter, entretenir, observer et corriger au bon moment.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-18",category:"Transmission",content:"Préparer l’avenir, c’est bâtir aujourd’hui des actifs agricoles mieux structurés et transmettre demain un savoir-faire utile.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-19",category:"Discipline",content:"La constance transforme les efforts dispersés en progrès visibles. En agriculture, la régularité est une force stratégique.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-20",category:"Impact",content:"Créer de la valeur agricole, c’est aussi faire vivre les territoires, développer les compétences et ouvrir des perspectives aux jeunes.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-21",category:"Responsabilité",content:"La confiance se mérite par la transparence des informations, la clarté des engagements et le suivi des actions.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-22",category:"Vision",content:"Nous ne voulons pas seulement parler du potentiel de la terre : nous voulons contribuer à le révéler par des projets concrets.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-23",category:"Équipe",content:"Aucune ambition agricole durable ne se réalise seul. Elle repose sur des équipes compétentes, des partenaires fiables et une coordination exigeante.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-24",category:"Persévérance",content:"Les saisons ne se commandent pas, mais la préparation, l’entretien et la rigueur du travail restent entre nos mains.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-25",category:"Filière",content:"Une plantation performante s’inscrit dans une chaîne de valeur : du matériel végétal à la production, jusqu’aux débouchés commerciaux.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-26",category:"Engagement",content:"Faire grandir AgriCapital, c’est faire progresser une vision avec méthode, humilité et responsabilité envers chaque partie prenante.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-27",category:"Avenir",content:"Investir la terre. Cultiver l’avenir. Une conviction qui appelle des actes, de la patience et une gestion responsable.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"editorial-28",category:"Exécution",content:"Les grandes ambitions deviennent crédibles lorsque chaque étape est documentée, mesurée et menée avec sérieux.",attribution:"Inocent KOFFI",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null},
{id:"scripture-01",category:"Foi",content:"Confie-toi en l’Éternel de tout ton cœur, et ne t’appuie pas sur ta sagesse.",attribution:"",source_reference:"Proverbes 3 : 5",source_url:"https://www.biblegateway.com/passage/?search=Proverbes%203%3A5&version=LSG",content_kind:"scripture",is_verified:true,starts_at:null,ends_at:null,pinned_until:null}
];
const isApprovedMessage=(message:Message)=>message.content_kind==="scripture"?message.is_verified:message.content_kind==="editorial"&&/^(agricapital|inocent[ ]+koffi)$/i.test(String(message.attribution||"").trim());
export default function InspirationTicker({compact=false}:{compact?:boolean}){
 const {user}=useAuth();
 const [items,setItems]=useState<Message[]>(FALLBACK);
 const [index,setIndex]=useState(0);
 const [cycle,setCycle]=useState(0);
 const [recent,setRecent]=useState<string[]>([]);
 const nextRef=useRef<()=>void>(()=>{});
 const [clock,setClock]=useState(Date.now());
 useEffect(()=>{const timer=window.setInterval(()=>setClock(Date.now()),30000);return()=>window.clearInterval(timer);},[]);
 const eligible=useMemo(()=>{const now=clock;return items.filter(m=>isApprovedMessage(m)&&(!m.starts_at||new Date(m.starts_at).getTime()<=now)&&(!m.ends_at||new Date(m.ends_at).getTime()>now));},[items,clock]);
 const next=useCallback(()=>{
  const pinned=eligible.filter(m=>m.pinned_until&&new Date(m.pinned_until).getTime()>Date.now());
  const pool=pinned.length?pinned:eligible;
  if(!pool.length)return;
  const available=pool.filter(m=>!recent.includes(m.id));
  const candidates=available.length?available:pool;
  const categories=[...new Set(candidates.map(m=>m.category))];
  const previousCategory=pool[index]?.category;
  const categoryChoices=categories.length>1?categories.filter(c=>c!==previousCategory):categories;
  const chosenCategory=categoryChoices[Math.floor(Math.random()*categoryChoices.length)]||categories[0];
  const inCategory=candidates.filter(m=>m.category===chosenCategory);
  const chosen=inCategory[Math.floor(Math.random()*inCategory.length)];
  const nextIndex=items.findIndex(m=>m.id===chosen.id);
  setIndex(nextIndex>=0?nextIndex:0);
  setRecent(old=>[...old,chosen.id].slice(-Math.max(8,Math.min(20,Math.floor(pool.length/4)))));
  setCycle(v=>v+1);
 },[eligible,index,items,recent]);
 useEffect(()=>{
  let alive=true;
  void (supabase as any).from("inspiration_messages")
   .select("id,category,content,attribution,source_reference,source_url,content_kind,is_verified,starts_at,ends_at,pinned_until")
   .eq("is_active",true)
   .then(({data,error}:any)=>{if(!alive||error||!data?.length)return;const now=Date.now();const pool=(data as Message[]).filter(m=>isApprovedMessage(m)&&(!m.starts_at||new Date(m.starts_at).getTime()<=now)&&(!m.ends_at||new Date(m.ends_at).getTime()>now));if(pool.length){const combined=[...FALLBACK,...pool];setItems(combined);const categories=[...new Set(combined.map(m=>m.category))];const chosen=categories[Math.floor(Math.random()*categories.length)];const choices=combined.filter(m=>m.category===chosen);const first=choices[Math.floor(Math.random()*choices.length)];setIndex(combined.findIndex(m=>m.id===first.id));}});
  return()=>{alive=false;};
 },[]);
 useEffect(()=>{nextRef.current=next;},[next]);
 useEffect(()=>{const timer=window.setInterval(()=>nextRef.current(),300000);return()=>window.clearInterval(timer);},[]);
 const item=items[index]||FALLBACK[0];
 useEffect(()=>{if(!item?.id||item.id.startsWith("fallback-")||!user?.id)return;void (supabase as any).from("inspiration_display_history").insert({message_id:item.id,displayed_to:user.id});},[item?.id,user?.id,cycle]);
 const isScripture=item.content_kind==="scripture";
 const reference=isScripture&&item.source_reference ? " • "+item.source_reference.trim().replace(/\s*[:：]\s*/g," : ").replace(/\s*-\s*/g," - ") : "";
 const attribution=!isScripture&&item.attribution?.trim()?" — "+item.attribution.trim():"";
 const ending=reference||attribution;
 return <div className={"inspiration-ticker flex min-w-0 items-center overflow-hidden rounded-md border border-[#D99A22]/55 bg-[#FBE7BD] px-3 "+(compact?"h-7":"h-8 w-full")} aria-label="Message AgriCapital" title={item.content}>
  <div className="min-w-0 flex-1 overflow-hidden"><div key={item.id+"-"+cycle} className="inspiration-marquee whitespace-nowrap text-[11px] font-medium text-[#50370A]"><span>{item.content}{ending}</span><span className="mx-10 text-[#B77912]/45">✦</span><span>{item.content}{ending}</span></div></div>
  <style>{"@keyframes inspiration-marquee{from{transform:translateX(0)}to{transform:translateX(-50%)}}.inspiration-marquee{display:inline-flex;align-items:center;width:max-content;animation:inspiration-marquee 34s linear infinite}.inspiration-ticker:hover .inspiration-marquee{animation-play-state:paused}@media(prefers-reduced-motion:reduce){.inspiration-marquee{animation:none;white-space:normal;width:auto}}"}</style>
 </div>;
}
