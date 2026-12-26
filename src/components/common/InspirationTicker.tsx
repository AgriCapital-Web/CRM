import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Sparkles } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";

type Message={id:string;category:string;content:string;attribution:string;source_reference:string|null;source_url:string|null;content_kind:string;is_verified:boolean;starts_at:string|null;ends_at:string|null;pinned_until:string|null};
const FALLBACK:Message[]=[
{id:"fallback-1",category:"Foi chrétienne",content:"Confie-toi en l’Éternel de tout ton cœur, et ne t’appuie pas sur ta sagesse.",attribution:"Bible — Louis Segond 1910",source_reference:"Proverbes 3:5",source_url:"https://www.biblegateway.com/passage/?search=Proverbes%203%3A5&version=LSG",content_kind:"scripture",is_verified:true,starts_at:null,ends_at:null,pinned_until:null},
{id:"fallback-2",category:"Agriculture & vision",content:"En agriculture, la patience n’est pas l’attente passive : c’est le soin régulier apporté au vivant.",attribution:"AgriCapital",source_reference:null,source_url:null,content_kind:"editorial",is_verified:false,starts_at:null,ends_at:null,pinned_until:null}
];
export default function InspirationTicker({compact=false}:{compact?:boolean}){
 const {user}=useAuth();
 const [items,setItems]=useState<Message[]>(FALLBACK);
 const [index,setIndex]=useState(0);
 const [cycle,setCycle]=useState(0);
 const [recent,setRecent]=useState<string[]>([]);
 const nextRef=useRef<()=>void>(()=>{});
 const [clock,setClock]=useState(Date.now());
 useEffect(()=>{const timer=window.setInterval(()=>setClock(Date.now()),30000);return()=>window.clearInterval(timer);},[]);
 const eligible=useMemo(()=>{const now=clock;return items.filter(m=>(m.content_kind==="editorial"||m.is_verified)&&(!m.starts_at||new Date(m.starts_at).getTime()<=now)&&(!m.ends_at||new Date(m.ends_at).getTime()>now));},[items,clock]);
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
   .then(({data,error}:any)=>{if(!alive||error||!data?.length)return;const now=Date.now();const pool=(data as Message[]).filter(m=>(!m.starts_at||new Date(m.starts_at).getTime()<=now)&&(!m.ends_at||new Date(m.ends_at).getTime()>now)&&(m.content_kind==="editorial"||m.is_verified));if(pool.length){setItems(pool);const categories=[...new Set(pool.map(m=>m.category))];const chosen=categories[Math.floor(Math.random()*categories.length)];const choices=pool.filter(m=>m.category===chosen);const first=choices[Math.floor(Math.random()*choices.length)];setIndex(pool.findIndex(m=>m.id===first.id));}});
  return()=>{alive=false;};
 },[]);
 useEffect(()=>{nextRef.current=next;},[next]);
 useEffect(()=>{const timer=window.setInterval(()=>nextRef.current(),300000);return()=>window.clearInterval(timer);},[]);
 const item=items[index]||FALLBACK[0];
 useEffect(()=>{if(!item?.id||item.id.startsWith("fallback-")||!user?.id)return;void (supabase as any).from("inspiration_display_history").insert({message_id:item.id,displayed_to:user.id});},[item?.id,user?.id,cycle]);
 const reference=item.source_reference?" · "+item.source_reference:"";
 return <div className={"inspiration-ticker flex min-w-0 items-center gap-2 overflow-hidden rounded-md border border-[#036E35]/15 bg-[#036E35]/[0.045] px-2.5 "+(compact?"h-7":"h-8 w-full")} aria-label="L’Instant Inspiration" title={item.content}>
  <span className="flex shrink-0 items-center gap-1 text-[9px] font-extrabold uppercase tracking-[0.12em] text-[#036E35]"><Sparkles className="h-3.5 w-3.5"/>{compact?"Inspiration":"L’Instant Inspiration"}</span><span className="h-3.5 w-px shrink-0 bg-[#036E35]/20"/>
  <div className="min-w-0 flex-1 overflow-hidden"><div key={item.id+"-"+cycle} className="inspiration-marquee whitespace-nowrap text-[11px] font-medium text-foreground/85"><span>{item.content}</span><span className="mx-8 text-[#036E35]/50">✦</span><span>{item.content}</span><span className="ml-3 text-[10px] font-semibold text-[#036E35]">— {item.attribution}{reference}</span></div></div>
  <span className="hidden shrink-0 rounded bg-[#036E35]/10 px-1.5 py-0.5 text-[9px] font-semibold text-[#036E35] sm:inline">{item.category}</span>
  <style>{"@keyframes inspiration-marquee{from{transform:translateX(0)}to{transform:translateX(-50%)}}.inspiration-marquee{display:inline-flex;align-items:center;width:max-content;animation:inspiration-marquee 34s linear infinite}.inspiration-ticker:hover .inspiration-marquee{animation-play-state:paused}@media(prefers-reduced-motion:reduce){.inspiration-marquee{animation:none;white-space:normal;width:auto}}"}</style>
 </div>;
}