Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204 });
  return new Response(JSON.stringify({
    success: false,
    error: "Endpoint retiré. Utilisez l'API actuelle d'AgriCapital."
  }), {
    status: 410,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" }
  });
});