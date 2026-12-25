import type { VercelRequest, VercelResponse } from "@vercel/node";
import { createClient } from "@supabase/supabase-js";
import nodemailer from "nodemailer";
import { encryptMailPassword, decryptMailPassword } from "./mail-credentials.js";
const URL=process.env.VITE_SUPABASE_URL||"https://rfzfsmpsuempafhkqhra.supabase.co";
const KEY=process.env.SUPABASE_SERVICE_ROLE_KEY||"";
const admin=()=>createClient(URL,KEY,{auth:{persistSession:false,autoRefreshToken:false}});
export default async function handler(req:VercelRequest,res:VercelResponse){
 res.setHeader("Cache-Control","no-store");
 if(req.method!=="POST"&&req.method!=="GET")return res.status(405).json({error:"Méthode non autorisée."});
 if(!KEY)return res.status(503).json({error:"Service serveur indisponible."});
 const db=admin(),auth=String(req.headers.authorization||""),internal=auth===`Bearer ${KEY}`;
 let actor:string|null=null;
 if(!internal){const token=auth.replace(/^Bearer\s+/i,"");if(!token)return res.status(401).json({error:"Authentification requise."});
 const {data,error}=await db.auth.getUser(token);if(error||!data.user)return res.status(401).json({error:"Session invalide."});actor=data.user.id;
 const {data:roles,error:roleError}=await db.from("user_roles").select("role").eq("user_id",actor);
 if(roleError||!(roles||[]).some((r:any)=>["pdg","dg","admin","super_admin","responsable_si_data"].includes(String(r.role))))return res.status(403).json({error:"Droits administrateur requis."});}
 const body=req.method==="GET"?{}:(req.body||{}),action=String(body.action||req.query.action||"status");
 try{
 if(action==="status"){if(!actor)return res.status(401).json({error:"Authentification requise."});
 const {data,error}=await db.from("central_mail_settings").select("email_address,display_name,smtp_host,smtp_port,smtp_secure,enabled,last_test_at,last_test_status,updated_at").eq("id",true).maybeSingle();
 if(error)throw error;return res.status(200).json({configured:!!data,settings:data||null});}
 if(action==="test"||action==="save"){if(!actor)return res.status(401).json({error:"Authentification requise."});
 const host=String(body.smtp_host||"mail.agricapital.ci").trim(),email=String(body.email_address||"infos@agricapital.ci").trim().toLowerCase(),port=Number(body.smtp_port||465),secure=port===465,password=String(body.password||"");
 if(host!=="mail.agricapital.ci"||email!=="infos@agricapital.ci"||![465,587].includes(port))return res.status(400).json({error:"Utilisez infos@agricapital.ci et mail.agricapital.ci (465 ou 587)."});
 if(!password&&action==="test")return res.status(400).json({error:"Saisissez le mot de passe SMTP pour tester."});
 if(action==="test"){const tx=nodemailer.createTransport({host,port,secure,auth:{user:email,pass:password},tls:{rejectUnauthorized:true,servername:host,minVersion:"TLSv1.2"}});try{await tx.verify();}finally{tx.close();}return res.status(200).json({verified:true});}
 const {data:old,error:readError}=await db.from("central_mail_settings").select("*").eq("id",true).maybeSingle();if(readError)throw readError;
 if(!old&&!password)return res.status(400).json({error:"Mot de passe SMTP requis pour la première configuration."});
 const encrypted=password?encryptMailPassword(password):{password_ciphertext:old.password_ciphertext,password_iv:old.password_iv,password_tag:old.password_tag};
 const activePassword=password||decryptMailPassword(old).password;
 const verifier=nodemailer.createTransport({host,port,secure,connectionTimeout:10000,greetingTimeout:10000,auth:{user:email,pass:activePassword},tls:{rejectUnauthorized:true,servername:host,minVersion:"TLSv1.2"}});
 try{await verifier.verify();}finally{verifier.close();}
 const now=new Date().toISOString();
 const {error}=await db.from("central_mail_settings").upsert({id:true,email_address:email,display_name:String(body.display_name||"AgriCapital").slice(0,100),smtp_host:host,smtp_port:port,smtp_secure:secure,...encrypted,credential_key_version:1,enabled:true,last_test_at:now,last_test_status:"verified",updated_by:actor,updated_at:now},{onConflict:"id"});
 if(error)throw error;return res.status(200).json({saved:true});}
 if(action==="recovery"){if(!internal)return res.status(403).json({error:"Accès interne uniquement."});
 const email=String(body.email||"").trim().toLowerCase();if(!/^[^\s@]+@[^\s@]+\\.[^\s@]+$/.test(email))return res.status(400).json({error:"Adresse invalide."});
 const {data,error}=await db.auth.admin.generateLink({type:"recovery",email,options:{redirectTo:"https://app.agricapital.ci/reset-password"}});
 if(error||!data?.properties?.action_link)throw error||new Error("Lien de récupération indisponible.");
 const {data:settings}=await db.from("central_mail_settings").select("*").eq("id",true).maybeSingle();if(!settings?.enabled)throw new Error("Envoi centralisé non configuré.");
 const password=decryptMailPassword(settings).password,tx=nodemailer.createTransport({host:settings.smtp_host,port:settings.smtp_port,secure:settings.smtp_secure,auth:{user:settings.email_address,pass:password},tls:{rejectUnauthorized:true,servername:settings.smtp_host,minVersion:"TLSv1.2"}});
 try{const link=data.properties.action_link;await tx.sendMail({from:{name:settings.display_name,address:settings.email_address},to:email,subject:"Réinitialisation de votre mot de passe AgriCapital",text:"Réinitialisez votre mot de passe : "+link,html:`<div style="font-family:Arial,sans-serif;line-height:1.6"><h2>Réinitialisation du mot de passe</h2><p>Une demande a été effectuée pour votre compte AgriCapital.</p><p><a href="${link}" style="background:#036e35;color:white;padding:12px 18px;text-decoration:none">Réinitialiser mon mot de passe</a></p><p>Si vous n'êtes pas à l'origine de cette demande, ignorez ce message.</p></div>`});}finally{tx.close();}
 return res.status(200).json({sent:true});}
 if(action==="client-notification"){
 if(!internal)return res.status(403).json({error:"Accès interne uniquement."});
 const clientId=String(body.clientId||"");
 if(!/^[0-9a-f-]{36}$/i.test(clientId))return res.status(400).json({error:"Client invalide."});
 const {data:preference,error:prefError}=await db.from("notification_client_preferences").select("email_notifications_enabled").eq("client_id",clientId).maybeSingle();
 if(prefError)throw prefError;
 if(preference?.email_notifications_enabled!==true)return res.status(403).json({error:"Le client n'a pas activé les notifications par e-mail."});
 const {data:recipient,error:clientError}=await db.from("clients").select("email,nom_complet").eq("id",clientId).maybeSingle();
 if(clientError)throw clientError;
 if(!recipient?.email)return res.status(400).json({error:"Adresse e-mail du client absente."});
 const subject=String(body.subject||"Information AgriCapital").replace(/[\r\n]+/g," ").slice(0,180);
 const content=String(body.content||"").slice(0,12000);
 if(!content.trim())return res.status(400).json({error:"Contenu vide."});
 const safe=content.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/\r?\n/g,"<br>");
 const {data:settings,error:settingsError}=await db.from("central_mail_settings").select("*").eq("id",true).maybeSingle();
 if(settingsError)throw settingsError;
 if(!settings?.enabled)throw new Error("Envoi centralisé non configuré.");
 const password=decryptMailPassword(settings).password;
 const tx=nodemailer.createTransport({host:settings.smtp_host,port:settings.smtp_port,secure:settings.smtp_secure,auth:{user:settings.email_address,pass:password},tls:{rejectUnauthorized:true,servername:settings.smtp_host,minVersion:"TLSv1.2"}});
 try{await tx.sendMail({from:{name:settings.display_name,address:settings.email_address},to:recipient.email,subject,text:content,html:`<div style="font-family:Arial,sans-serif;line-height:1.6">${safe}</div>`});}finally{tx.close();}
 return res.status(200).json({sent:true,recipient:recipient.email});
 }
 return res.status(400).json({error:"Action inconnue."});
 }catch(e:any){console.error("[central-mail]",String(e?.message||e).slice(0,250));return res.status(500).json({error:String(e?.message||"Erreur serveur").slice(0,250)});}
}