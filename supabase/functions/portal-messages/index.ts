Deno.serve((req) => new Response(JSON.stringify({
  success:false,
  error:"Cette fonction a été dépréciée. Utilisez portal-messaging."
}),{status:410,headers:{"Content-Type":"application/json","Access-Control-Allow-Origin":"*"}}));