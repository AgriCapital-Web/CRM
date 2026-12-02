import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
Deno.serve(async()=>new Response(JSON.stringify({ok:false,message:"Import endpoint locked after one-time use; use the GitHub extraction pipeline."}),{status:410,headers:{"content-type":"application/json"}}));