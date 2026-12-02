import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders as baseCors } from "npm:@supabase/supabase-js@2/cors";

const corsHeaders = {
  ...baseCors,
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-portal-session, x-supabase-client-platform, x-supabase-client-platform-version, x-supabase-client-runtime, x-supabase-client-runtime-version",
};
import { verifyPortalSession, phoneMatches } from "../_shared/portal-session.ts";
import { buildAgriPlanDemo, isAgriPlanDemoPhone } from "../_shared/agriplan-demo.ts";

// Portail AgriPlan (lecture seule + messagerie client).
// Toute la logique métier reste côté CRM : cette fonction ne fait qu'exposer,
// via la base commune, les données du client identifié par son téléphone.

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

const norm = (v: unknown) => String(v ?? "").replace(/\D/g, "").replace(/^0+/, "").replace(/^225/, "");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });

  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), {
      status,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });

  try {
    const { action = "lookup", telephone, message, plantation_id, echeance_id, kkiapay_transaction_id } =
      await req.json().catch(() => ({}));
    if (!telephone || typeof telephone !== "string") return json({ success: false, error: "Téléphone requis" }, 400);

    const sessionPhone = await verifyPortalSession(req.headers.get("x-portal-session"));
    if (!sessionPhone || !phoneMatches(sessionPhone, telephone)) {
      return json({ success: false, error: "Session expirée ou non autorisée" }, 401);
    }

    // ---- Compte de démonstration AgriPlan (05 64 55 17 17) --------------
    // Aucun accès en base : dossier synthétisé depuis l'offre réelle du CRM.
    if (isAgriPlanDemoPhone(telephone)) {
      const { data: offreRows } = await supabase
        .from("agriplan_offre")
        .select("*")
        .eq("actif", true)
        .limit(1);
      const offre = offreRows?.[0] ?? null;
      const demo = buildAgriPlanDemo(offre);

      if (action === "send_message") {
        return json({ success: true, simulation: true });
      }
      if (action === "pay_echeance") {
        return json({ success: true, simulation: true, demo: true });
      }

      return json({
        success: true,
        demo: true,
        ...demo,
        offres: offre ? [offre] : [],
        synced_at: new Date().toISOString(),
      });
    }

    // Résolution du client AgriPlan par suffixe de numéro (formats hétérogènes).
    const suffix = norm(telephone).slice(-8);
    const { data: candidates } = await supabase
      .from("agriplan_clients")
      .select("*")
      .or(`telephone.ilike.%${suffix}%,whatsapp.ilike.%${suffix}%`)
      .limit(20);

    const client = (candidates || []).find(
      (c: any) => phoneMatches(c.telephone, telephone) || phoneMatches(c.whatsapp, telephone),
    );

    if (!client) return json({ success: false, error: "Aucun dossier AgriPlan associé à ce numéro", not_found: true }, 200);
    if (client.portail_actif === false) {
      return json({ success: false, error: "Votre accès au portail AgriPlan est momentanément désactivé." }, 403);
    }

    // Messagerie : le client peut écrire à l'agent technique (source unique = base commune).
    if (action === "send_message") {
      const body = String(message ?? "").trim().slice(0, 2000);
      if (!body) return json({ success: false, error: "Message vide" }, 400);
      const { error } = await supabase.from("agriplan_messages").insert({
        client_id: client.id,
        plantation_id: plantation_id || null,
        auteur_type: "client",
        auteur_nom: client.nom_complet,
        message: body,
      });
      if (error) return json({ success: false, error: error.message }, 400);
      return json({ success: true });
    }

    // Paiement d'une échéance (seule écriture autorisée depuis le portail).
    // En l'absence de clé KKiaPay configurée, le portail fonctionne en mode simulation.
    if (action === "pay_echeance") {
      const echeanceId = String(echeance_id ?? "");
      if (!echeanceId) return json({ success: false, error: "echeance_id requis" }, 400);

      const { data: ech } = await supabase
        .from("agriplan_echeances")
        .select("*")
        .eq("id", echeanceId)
        .eq("client_id", client.id)
        .maybeSingle();
      if (!ech) return json({ success: false, error: "Échéance introuvable" }, 404);
      if (ech.statut === "payee") return json({ success: false, error: "Échéance déjà réglée" }, 400);

      const kkiapayKey = Deno.env.get("KKIAPAY_PRIVATE_KEY");
      const txId = typeof kkiapay_transaction_id === "string" ? kkiapay_transaction_id : null;
      let simulation = false;

      if (kkiapayKey && txId) {
        const res = await fetch("https://api.kkiapay.me/api/v1/transactions/status", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-api-key": Deno.env.get("KKIAPAY_PUBLIC_KEY") ?? "",
            "x-private-key": kkiapayKey,
            "x-secret-key": Deno.env.get("KKIAPAY_SECRET_KEY") ?? "",
          },
          body: JSON.stringify({ transactionId: txId }),
        }).catch(() => null);
        const verif = res && res.ok ? await res.json().catch(() => null) : null;
        if (!verif || String(verif.status).toUpperCase() !== "SUCCESS") {
          return json({ success: false, error: "Transaction non vérifiée par KKiaPay" }, 402);
        }
      } else {
        simulation = true;
      }

      const montantPaye = Number(ech.montant_paye ?? 0) + Number(ech.montant ?? 0);
      const { error: upErr } = await supabase
        .from("agriplan_echeances")
        .update({ montant_paye: montantPaye, statut: "payee", updated_at: new Date().toISOString() })
        .eq("id", echeanceId);
      if (upErr) return json({ success: false, error: upErr.message }, 400);

      if (ech.vente_id) {
        await supabase.rpc("agriplan_recompute_vente", { _vente_id: ech.vente_id });
      }
      await supabase.from("agriplan_evenements").insert({
        client_id: client.id,
        entity_type: "echeance",
        entity_id: echeanceId,
        action: simulation ? "paiement_simule" : "paiement_portail",
        details: `${ech.libelle ?? "Échéance"} — ${ech.montant} FCFA${txId ? ` (tx ${txId})` : ""}`,
        visible_client: true,
      });

      return json({ success: true, simulation });
    }

    const [ventes, echeances, plantations, visites, documents, messages, evenements, offres] = await Promise.all([
      supabase.from("agriplan_ventes").select("*").eq("client_id", client.id).order("date_vente", { ascending: false }),
      supabase.from("agriplan_echeances").select("*").eq("client_id", client.id).order("date_echeance", { ascending: true }),
      supabase.from("agriplan_plantations").select("*").eq("client_id", client.id).order("created_at", { ascending: false }),
      supabase.from("agriplan_visites").select("*").eq("client_id", client.id).eq("publie", true).order("date_visite", { ascending: false }),
      supabase.from("agriplan_documents").select("*").eq("client_id", client.id).eq("visible_client", true).order("created_at", { ascending: false }),
      supabase.from("agriplan_messages").select("*").eq("client_id", client.id).order("created_at", { ascending: true }).limit(200),
      supabase.from("agriplan_evenements").select("*").eq("client_id", client.id).eq("visible_client", true).order("created_at", { ascending: false }).limit(50),
      supabase.from("agriplan_offre").select("*").eq("actif", true),
    ]);

    // PII minimale : on n'expose que ce dont le portail a besoin.
    const { created_by, archived_by, suspended_by, notes, numero_piece, piece_identite_url, ...safeClient } = client as any;

    return json({
      success: true,
      client: safeClient,
      ventes: ventes.data || [],
      echeances: echeances.data || [],
      plantations: plantations.data || [],
      visites: visites.data || [],
      documents: documents.data || [],
      messages: messages.data || [],
      evenements: evenements.data || [],
      offres: offres.data || [],
      synced_at: new Date().toISOString(),
    });
  } catch (e) {
    console.error("agriplan-portal error", e);
    return json({ success: false, error: "Erreur interne" }, 500);
  }
});
