import { useEffect, useState } from "react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import { Mail, Save, ShieldCheck, Loader2, RefreshCw } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";

type Settings = { email_address:string; display_name:string; smtp_host:string; smtp_port:number; smtp_secure:boolean; enabled:boolean; last_test_at:string|null; last_test_status:string|null };
export default function GestionMailCentral(){
 const {toast}=useToast();
 const [settings,setSettings]=useState<Settings|null>(null);
 const [password,setPassword]=useState("");
 const [loading,setLoading]=useState(true);
 const [saving,setSaving]=useState(false);
 const [testing,setTesting]=useState(false);
 const [error,setError]=useState("");
 const token=async()=>{const {data}=await supabase.auth.getSession();return data.session?.access_token||"";};
 const call=async(action:string,extra:Record<string,unknown>={})=>{
  const access=await token();if(!access)throw new Error("Session expirée. Reconnectez-vous.");
  const response=await fetch("/api/central-mail",{method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+access},body:JSON.stringify({action,...extra})});
  const result=await response.json().catch(()=>({}));if(!response.ok)throw new Error(result.error||"Opération impossible.");return result;
 };
 const load=async()=>{setLoading(true);setError("");try{const result=await call("status");setSettings(result.settings||{email_address:"infos@agricapital.ci",display_name:"AgriCapital",smtp_host:"mail.agricapital.ci",smtp_port:465,smtp_secure:true,enabled:false,last_test_at:null,last_test_status:null});}catch(e:any){setError(e.message||"Chargement impossible.");}finally{setLoading(false);}};
 useEffect(()=>{void load();},[]);
 const test=async()=>{setTesting(true);try{await call("test",{email_address:"infos@agricapital.ci",smtp_host:"mail.agricapital.ci",smtp_port:settings?.smtp_port||465,password});toast({title:"Connexion SMTP vérifiée",description:"Le serveur accepte les identifiants fournis."});}catch(e:any){toast({title:"Échec du test SMTP",description:e.message,variant:"destructive"});}finally{setTesting(false);}};
 const save=async()=>{setSaving(true);try{await call("save",{email_address:"infos@agricapital.ci",display_name:settings?.display_name||"AgriCapital",smtp_host:"mail.agricapital.ci",smtp_port:settings?.smtp_port||465,password});setPassword("");toast({title:"Configuration enregistrée",description:"Le secret SMTP est chiffré côté serveur."});await load();}catch(e:any){toast({title:"Enregistrement impossible",description:e.message,variant:"destructive"});}finally{setSaving(false);}};
 if(loading)return <div className="flex items-center gap-2 p-6 text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin"/>Chargement de la configuration…</div>;
 return <div className="space-y-4">
  <Card><CardHeader><div className="flex items-center gap-2"><Mail className="h-5 w-5"/><CardTitle>Expéditeur central AgriCapital</CardTitle></div><CardDescription>Boîte technique indépendante des messageries personnelles des équipes. Elle ne doit jamais être ajoutée à mailbox_connections.</CardDescription></CardHeader>
   <CardContent className="space-y-4">
    {error&&<p className="text-sm text-destructive">{error}</p>}
    <div className="flex items-center gap-2"><Badge variant={settings?.enabled?"default":"secondary"}>{settings?.enabled?"Activé":"Non configuré"}</Badge><span className="text-sm text-muted-foreground">Adresse fixe : infos@agricapital.ci</span></div>
    <div className="grid gap-4 sm:grid-cols-2">
     <div className="space-y-2"><Label>Adresse d’expédition</Label><Input value="infos@agricapital.ci" readOnly/></div>
     <div className="space-y-2"><Label>Nom affiché</Label><Input value={settings?.display_name||"AgriCapital"} onChange={e=>setSettings(s=>s?{...s,display_name:e.target.value}:s)}/></div>
     <div className="space-y-2"><Label>Serveur SMTP</Label><Input value="mail.agricapital.ci" readOnly/></div>
     <div className="space-y-2"><Label>Port sécurisé</Label><Input value={String(settings?.smtp_port||465)} onChange={e=>setSettings(s=>s?{...s,smtp_port:Number(e.target.value)}:s)} /></div>
    </div>
    <div className="space-y-2"><Label>Mot de passe SMTP</Label><Input type="password" autoComplete="new-password" value={password} onChange={e=>setPassword(e.target.value)} placeholder="Saisir le mot de passe dans cet écran sécurisé"/><p className="text-xs text-muted-foreground">Le mot de passe n’est jamais affiché ni renvoyé au navigateur. Laissez vide pour conserver le secret déjà enregistré.</p></div>
    <div className="flex flex-wrap gap-2"><Button onClick={test} disabled={testing||!password}>{testing?<Loader2 className="mr-2 h-4 w-4 animate-spin"/>:<ShieldCheck className="mr-2 h-4 w-4"/>}Tester SMTP</Button><Button onClick={save} disabled={saving||(!password&&!settings?.enabled)}>{saving?<Loader2 className="mr-2 h-4 w-4 animate-spin"/>:<Save className="mr-2 h-4 w-4"/>}Enregistrer</Button><Button variant="outline" onClick={()=>void load()}><RefreshCw className="mr-2 h-4 w-4"/>Actualiser</Button></div>
    <div className="rounded-lg border p-3 text-sm space-y-1"><p className="font-medium">Utilisation prévue</p><p>• Réinitialisation des mots de passe des équipes internes.</p><p>• Notifications par e-mail uniquement si le client les a expressément activées.</p><p>• SMS, WhatsApp et notifications dans l’application restent indépendants.</p></div>
   </CardContent>
  </Card>
 </div>;
}
