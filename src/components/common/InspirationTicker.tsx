import { useCallback, useEffect, useState } from "react";
import { Sparkles } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";

type Message = { id: string; category: string; content: string; attribution: string; source_reference: string | null };
const FALLBACK: Message[] = [
 { id:"b1", category:"Foi chrétienne", content:"Confie-toi en l’Éternel de tout ton cœur, et ne t’appuie pas sur ta sagesse.", attribution:"Bible — Louis Segond", source_reference:"Proverbes 3:5" },
 { id:"b2", category:"Agriculture & vision", content:"La terre enseigne la patience : les résultats durables se préparent bien avant la récolte.", attribution:"AgriCapital", source_reference:null },
 { id:"b3", category:"Entrepreneuriat & leadership", content:"Une vision utile se reconnaît aux décisions concrètes qui la font avancer.", attribution:"AgriCapital", source_reference:null }
];
export default function InspirationTicker({ compact = false }: { compact?: boolean }) {
 const [items,setItems] = useState<Message[]>(FALLBACK);
 const [index,setIndex] = useState(0);
 const [cycle,setCycle] = useState(0);
 const next = useCallback(() => {
  setIndex(old => { if(items.length < 2) return 0; let n=old; while(n===old) n=Math.floor(Math.random()*items.length); return n; });
  setCycle(v => v+1);
 },[items.length]);
 useEffect(() => {
  let alive=true;
  void supabase.from("inspiration_messages").select("id,category,content,attribution,source_reference").eq("is_active",true)
   .then(({data,error}) => { if(!alive || error || !data?.length) return; setItems(data as Message[]); setIndex(Math.floor(Math.random()*data.length)); });
  return () => { alive=false; };
 },[]);
 useEffect(() => { const timer=window.setInterval(next,300000); return () => window.clearInterval(timer); },[next]);
 const item=items[index] || FALLBACK[0];
 const reference=item.source_reference ? " · "+item.source_reference : "";
 return <div className={"inspiration-ticker flex min-w-0 items-center gap-2 overflow-hidden rounded-md border border-[#036E35]/15 bg-[#036E35]/[0.045] px-2.5 "+(compact?"h-7":"h-8 w-full")} aria-label="L’Instant Inspiration">
  <span className="flex shrink-0 items-center gap-1 text-[9px] font-extrabold uppercase tracking-[0.12em] text-[#036E35]"><Sparkles className="h-3.5 w-3.5"/>{compact?"Inspiration":"L’Instant Inspiration"}</span>
  <span className="h-3.5 w-px shrink-0 bg-[#036E35]/20"/>
  <div className="min-w-0 flex-1 overflow-hidden"><div key={item.id+"-"+cycle} className="inspiration-marquee whitespace-nowrap text-[11px] font-medium text-foreground/85"><span>{item.content}</span><span className="mx-8 text-[#036E35]/50">✦</span><span>{item.content}</span><span className="ml-3 text-[10px] font-semibold text-[#036E35]">— {item.attribution}{reference}</span></div></div>
  <span className="hidden shrink-0 rounded bg-[#036E35]/10 px-1.5 py-0.5 text-[9px] font-semibold text-[#036E35] sm:inline">{item.category}</span>
  <style>{"@keyframes inspiration-marquee{from{transform:translateX(0)}to{transform:translateX(-50%)}}.inspiration-marquee{display:inline-flex;align-items:center;width:max-content;animation:inspiration-marquee 34s linear infinite}.inspiration-ticker:hover .inspiration-marquee{animation-play-state:paused}@media(prefers-reduced-motion:reduce){.inspiration-marquee{animation:none;white-space:normal;width:auto}}"}</style>
 </div>;
}