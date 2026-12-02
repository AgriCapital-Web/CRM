Deno.serve(async () => new Response(JSON.stringify({
  success: false,
  error: "Fonction retirée. Le modèle actuel utilise le rôle PDG comme administrateur global.",
}), {
  status: 410,
  headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
}));