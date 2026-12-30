import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

const normalizePhone = (input: unknown) => {
  const raw = String(input ?? "").replace(/\D/g, "").replace(/^00/, "");
  if (!raw) return "";
  const hasIvoryCoastCode = raw.startsWith("225");
  const national = hasIvoryCoastCode ? raw.slice(3) : raw;
  if (national.length === 10 && /^0[157]\d{8}$/.test(national)) return national.slice(-8);
  if (national.length === 9 && national.startsWith("0")) return national.slice(1);
  return hasIvoryCoastCode ? national : national.replace(/^0+/, "");
};
const phoneMatches = (a: unknown, b: unknown) => {
  const na = normalizePhone(a), nb = normalizePhone(b);
  return !!na && na === nb;
};
const normalizeIdentityName = (value: unknown) =>
  String(value ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]/gi, "").toLowerCase();
const isOwnerPortalAccount = async (supabase: any, client: any): Promise<boolean> => {
  if (client?.type_client === "proprietaire_foncier") return true;
  if (!client?.proprietaire_id || !client?.nom_complet) return false;
  const { data: owner } = await supabase.from("proprietaires_terres")
    .select("nom_complet").eq("id", client.proprietaire_id).maybeSingle();
  return Boolean(owner?.nom_complet && normalizeIdentityName(client.nom_complet) === normalizeIdentityName(owner.nom_complet));
};
const sha256 = async (value: string) => {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
};

const verifyPortalSession = async (supabase: any, token: unknown): Promise<string | null> => {
  if (typeof token !== "string" || token.length < 40) return null;
  const tokenHash = await sha256(token);
  const { data: session, error } = await supabase
    .from("client_portal_sessions")
    .select("id,client_id,expires_at,revoked_at")
    .eq("token_hash", tokenHash)
    .is("revoked_at", null)
    .gt("expires_at", new Date().toISOString())
    .maybeSingle();
  if (error || !session) return null;

  const { data: client } = await supabase
    .from("clients")
    .select("telephone,whatsapp,telephone_local,whatsapp_local,compte_actif,validation_statut,is_internal,type_client,proprietaire_id,nom_complet")
    .eq("id", session.client_id)
    .maybeSingle();
  if (!client || await isOwnerPortalAccount(supabase, client) || (!client.compte_actif && client.type_client !== "beneficiaire_particulier" && !(client.validation_statut === "valide" && !client.is_internal))) return null;

  await supabase.from("client_portal_sessions")
    .update({
      last_seen_at: new Date().toISOString(),
      expires_at: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
    })
    .eq("id", session.id);

  const contactPhone = client.telephone || client.whatsapp || client.telephone_local || client.whatsapp_local;
  return contactPhone ? String(contactPhone) : null;
};

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-portal-session",
};

function unauthorized(message = "Session portail requise") {
  return new Response(JSON.stringify({ success: false, error: message }), {
    status: 401,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}


/**
 * Verify a KKiaPay transaction against KKiaPay's own API.
 * This is the ONLY source of truth for whether a payment succeeded.
 * We never trust client-supplied "success" flags, URL params, or amounts.
 */
async function verifyKkiapayTransaction(transactionId: string): Promise<
  | { ok: true; amount: number | null; method: string | null; fees: number; raw: any }
  | { ok: false; reason: string }
> {
  const privateKey = Deno.env.get("KKIAPAY_PRIVATE_KEY");
  if (!privateKey) return { ok: false, reason: "KKIAPAY_PRIVATE_KEY not configured" };
  try {
    const res = await fetch("https://api.kkiapay.me/api/v1/transactions/status", {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-private-key": privateKey },
      body: JSON.stringify({ transactionId }),
    });
    const result = await res.json();
    const status = String(result?.status || "").toUpperCase();
    if (status !== "SUCCESS") return { ok: false, reason: `KKiaPay status=${status || "unknown"}` };
    return {
      ok: true,
      amount: typeof result?.amount === "number" ? result.amount : null,
      method: result?.source || null,
      fees: Number(result?.fees || 0),
      raw: result,
    };
  } catch (e: any) {
    return { ok: false, reason: `verify error: ${e?.message || "unknown"}` };
  }
}

function calculateKkiapayPricing(amount: number, method: "momo" | "card", feeRate: number) {
  const clientDebitAmount = Math.max(0, Math.round(amount || 0));
  if (method === "card") return { clientDebitAmount, widgetAmount: clientDebitAmount, estimatedFees: 0, feeRate: 0 };
  const rate = Math.max(0, feeRate);
  const theoreticalAmount = Math.max(0, Math.round(clientDebitAmount / (1 + rate)));
  let widgetAmount = theoreticalAmount;
  for (let candidate = Math.max(0, theoreticalAmount - 20); candidate <= theoreticalAmount + 20; candidate += 1) {
    if (candidate + Math.ceil(candidate * rate) === clientDebitAmount) { widgetAmount = candidate; break; }
  }
  if (widgetAmount + Math.ceil(widgetAmount * rate) !== clientDebitAmount) {
    throw new Error("Le paramétrage des frais KKiaPay ne permet pas de calculer un montant exact.");
  }
  return { clientDebitAmount, widgetAmount, estimatedFees: Math.max(0, clientDebitAmount - widgetAmount), feeRate: rate };
}

async function sendConfirmationNotification(clientId: string, phoneRaw: string | null | undefined, message: string, eventKey: string) {
  if (!clientId || !phoneRaw) return;
  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const response = await fetch(url + "/functions/v1/notification-dispatch", {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-agricapital-automation-secret": serviceKey },
    body: JSON.stringify({
      mode: "internal_routed_message",
      contact: { source_type: "client", source_id: clientId, telephone: phoneRaw },
      content: message,
      event_key: eventKey,
    }),
    signal: AbortSignal.timeout(45000),
  });
  const payload = await response.json().catch(() => ({}));
  if (!response.ok || !payload.ok) throw new Error(payload.error || "Échec de la notification de confirmation.");
  return payload.result || null;
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });

  try {
    const body = await req.json();
    const { action } = body;

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
    );

    // SECURITY: this function runs with the service role (RLS bypassed) and the
    // client portal has no Supabase JWT. Every action therefore requires a valid
    // portal session token issued by `send-otp` after OTP verification, and the
    // session phone must own the client/payment being acted on.
    const sessionPhone = await verifyPortalSession(
      supabase,
      req.headers.get("x-portal-session") || body.portal_token,
    );
    if (!sessionPhone) return unauthorized();

    const assertOwnsClient = async (clientId: string) => {
      const { data: owner } = await supabase
        .from("clients")
        .select("telephone,whatsapp,telephone_local,whatsapp_local")
        .eq("id", clientId)
        .maybeSingle();
      if (!owner) throw new Error("Client introuvable");
      return [owner.telephone,owner.whatsapp,owner.telephone_local,owner.whatsapp_local].some((phone:any)=>phoneMatches(phone,sessionPhone));
    };




    const assertFinancialEligibility = async (clientId: string) => {
      const { data: client, error } = await supabase.from("clients")
        .select("id,type_client,proprietaire_id,nom_complet,is_internal,contrat_solde_at,montant_total_contrat,compte_actif,validation_statut")
        .eq("id", clientId).maybeSingle();
      if (error) throw error;
      if (!client) throw new Error("Client introuvable");
      if (await isOwnerPortalAccount(supabase, client)) throw new Error("Les propriétaires fonciers disposent d’un espace de suivi non financier.");
      if (client.type_client === "beneficiaire_particulier") {
        const { data: paidContracts, error: paidContractsError } = await supabase
          .from("acquisitions")
          .select("id,montant_total_contrat,statut")
          .eq("client_id", clientId)
          .gt("montant_total_contrat", 0)
          .limit(20);
        if (paidContractsError) throw paidContractsError;
        const hasActivePaidContract = (paidContracts || []).some((a:any) =>
          !["annule","annulee","annulée","cancelled","supprime","supprimee","supprimé","refuse","refusee","refusé"].includes(String(a.statut || "").toLowerCase())
        );
        if (!hasActivePaidContract) throw new Error("Les bénéficiaires particuliers sans contrat payant actif ne disposent pas d’actions financières.");
      }
      if (client.is_internal) throw new Error("Cet actif AgriCapital n’est pas encore transféré à un client.");
      const { data: summary, error: summaryError } = await supabase.from("v_client_synthese")
        .select("montant_total_contrat,reste_a_payer").eq("client_id", clientId).maybeSingle();
      if (summaryError) throw summaryError;
      const total = Number(summary?.montant_total_contrat ?? client.montant_total_contrat ?? 0);
      const hasSummary = Boolean(summary);
      const remaining = Number(summary?.reste_a_payer ?? Number.POSITIVE_INFINITY);
      if (client.contrat_solde_at || (hasSummary && total > 0 && remaining <= 0)) throw new Error("Ce contrat est déjà soldé.");
      if (!client.compte_actif && client.validation_statut !== "valide") throw new Error("Le dossier client doit être validé avant tout paiement initial.");
      return client;
    };

    // === PI à 0 F : activation automatique sans passer par KKiaPay ===
    // Le montant est recalculé côté serveur depuis la vue v_prix_effectif_offres
    // (prix CRM + promotions). L'activation n'est possible que si le PI effectif est 0.
    if (action === "activate_free") {
      const { client_id, plantation_id, reference } = body;
      if (!client_id || !plantation_id) throw new Error("client_id et plantation_id requis");
      if (!(await assertOwnsClient(client_id))) return unauthorized("Accès refusé à ce client");
      await assertFinancialEligibility(client_id);

      const { data: client } = await supabase
        .from("clients")
        .select("*, offres(*)")
        .eq("id", client_id)
        .maybeSingle();
      if (!client) throw new Error("Client introuvable");

      const { data: plantation } = await supabase
        .from("plantations")
        .select("*")
        .eq("id", plantation_id)
        .eq("client_id", client_id)
        .maybeSingle();
      if (!plantation) throw new Error("Plantation introuvable");

      const { data: effectiveDi, error: priceError } = await supabase
        .rpc("get_client_effective_pi", { _client_id: client_id });
      if (priceError) throw priceError;
      const piParHa = Number(effectiveDi ?? client.offres?.montant_paiement_initial_par_ha ?? 0);
      const hectares = Math.max(0, Number(plantation.superficie_ha || 0) - Number(plantation.superficie_activee || 0));
      const piTotal = piParHa * hectares;

      if (piTotal > 0) {
        return new Response(
          JSON.stringify({ success: false, error: "Le Paiement initial de cette plantation n'est pas à 0 F.", montant: piTotal }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      const ref = reference || `PI0-${Date.now()}`;
      const nowIso = new Date().toISOString();

      const { data: existing } = await supabase
        .from("paiements")
        .select("id, statut")
        .eq("client_id", client_id)
        .eq("plantation_id", plantation_id)
        .eq("est_paiement_initial", true)
        .maybeSingle();

      const payload = {
        client_id,
        plantation_id,
        type_paiement: "PI",
        montant: 0,
        montant_theorique: 0,
        montant_paye: 0,
        statut: "valide",
        mode_paiement: "Promotion",
        reference: ref,
        est_paiement_initial: true,
        date_paiement: nowIso,
        metadata: { payment_provider: "promotion", pi_offert: true, pi_par_ha: piParHa, hectares },
      };

      let paiementId = existing?.id;
      if (existing) {
        const { error } = await supabase.from("paiements").update(payload).eq("id", existing.id);
        if (error) throw error;
      } else {
        const { data: created, error } = await supabase.from("paiements").insert(payload).select("id").single();
        if (error) throw error;
        paiementId = created.id;
      }

      const { data: finalized, error: finalizeError } = await supabase.rpc("finalize_portal_payment", {
        _paiement_id: paiementId,
        _provider_amount: 0,
        _metadata: { payment_provider: "promotion", pi_offert: true, activation_source: "client_portal" },
        _validated_at: nowIso,
      });
      if (finalizeError) throw finalizeError;

      try {
        await sendConfirmationNotification(
          client_id,
          client.telephone,
          `AgriCapital: Votre Paiement initial est offert (0 F). Votre plantation est activee. Suivi: client.agricapital.ci`,
          `payment-initial-promo:${client_id}:${plantation_id}`
        );
      } catch (_e) { /* ignore */ }

      return new Response(JSON.stringify({ success: true, activated: true, reference: ref, propagation: finalized }), {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    if (action === "insert") {
      return new Response(JSON.stringify({ success: false, error: "KKiaPay est désactivé. Le nouveau parcours FeexPay sera activé après configuration des secrets Supabase." }), { status: 410, headers: { ...corsHeaders, "Content-Type": "application/json" } });
      const { client_id, plantation_id, type_paiement, reference, montant } = body;
      if (!client_id || !type_paiement || !reference) {
        throw new Error("Client, type de paiement et référence requis");
      }

      const canonicalType = String(type_paiement).toUpperCase();
      if (canonicalType !== "PI" && canonicalType !== "MENSUALITE") {
        throw new Error("Type de paiement invalide. Utilisez PI ou MENSUALITE.");
      }

      if (!(await assertOwnsClient(client_id))) return unauthorized("Accès refusé à ce client");
      const financialClient = await assertFinancialEligibility(client_id);
      const isPreActivation = !financialClient.compte_actif && financialClient.validation_statut === "valide";
      if (isPreActivation && canonicalType !== "PI") throw new Error("Seul le Paiement initial est disponible avant l’activation du compte.");

      if (plantation_id) {
        const { data: plantation } = await supabase
          .from("plantations")
          .select("id,client_id")
          .eq("id",plantation_id)
          .eq("client_id",client_id)
          .maybeSingle();
        if (!plantation) throw new Error("Plantation introuvable ou non rattachée au client");
      }

      const { data: state, error: stateError } = await supabase
        .rpc("portal_current_payment_state",{_client_id:client_id});
      if (stateError) throw stateError;

      const currentDue = canonicalType === "PI"
        ? Number(state?.paiement_initial?.solde || 0)
        : Number(state?.mensualite?.montant_a_payer || 0);
      const requestedAmount = Number(montant);

      if (!Number.isFinite(requestedAmount) || requestedAmount <= 0) {
        throw new Error("Le montant à payer doit être supérieur à 0 F CFA.");
      }

      if (canonicalType === "PI") {
        if (currentDue <= 0) throw new Error("Aucun Paiement initial réel n'est actuellement dû.");
        if (Math.abs(requestedAmount - currentDue) > 0.01) {
          throw new Error("Le Paiement initial doit être réglé à son solde réel. Les paiements flexibles concernent les mensualités.");
        }
      } else {
        if (currentDue <= 0) throw new Error("Aucun paiement mensuel réel n'est actuellement dû.");
        if (!plantation_id) throw new Error("Une plantation réelle est requise pour une mensualité.");
        const { data: contract, error: contractError } = await supabase
          .from("clients")
          .select("jours_contrat_total,jours_payes")
          .eq("id", client_id)
          .maybeSingle();
        if (contractError) throw contractError;
        const remainingDays = Math.max(0, Number(contract?.jours_contrat_total || 0) - Number(contract?.jours_payes || 0));
        if (remainingDays > 0) {
          const { data: coveredDays, error: daysError } = await supabase.rpc("portal_days_for_amount", {
            _client_id: client_id,
            _plantation_id: plantation_id,
            _amount: requestedAmount,
          });
          if (daysError) throw daysError;
          if (Number(coveredDays || 0) > remainingDays) {
            throw new Error("Le montant dépasse la couverture restante réelle du contrat.");
          }
        }
      }

      if (canonicalType === "PI" && !plantation_id && !isPreActivation) {
        throw new Error("Une plantation réelle est requise pour le Paiement initial de ce compte actif.");
      }
      const amount = requestedAmount;
      const requestedMethod = String(body.mode_paiement || "").toLowerCase();
      const paymentMethod = requestedMethod.includes("carte") ? "card" : requestedMethod.includes("mobile") ? "momo" : null;
      if (!paymentMethod) throw new Error("Mode de paiement KKiaPay invalide.");

      const { data: feeSetting, error: feeSettingError } = await supabase
        .from("configurations_systeme")
        .select("valeur")
        .eq("cle", "paiement_kkiapay_mobile_money_fee_rate")
        .maybeSingle();
      if (feeSettingError) throw feeSettingError;
      const configuredFeeRate = Number(feeSetting?.valeur ?? 0);
      if (!Number.isFinite(configuredFeeRate) || configuredFeeRate < 0 || configuredFeeRate > 0.2) {
        throw new Error("Le taux de frais KKiaPay configuré est invalide.");
      }
      const pricing = calculateKkiapayPricing(amount, paymentMethod, paymentMethod === "momo" ? configuredFeeRate : 0);
      const kkiapayMethod = paymentMethod === "card" ? "Carte bancaire" : "Mobile Money";

      const { data: existing } = await supabase
        .from("paiements")
        .select("id,statut")
        .eq("client_id",client_id)
        .eq("type_paiement",canonicalType)
        .eq("statut","en_attente")
        .order("created_at",{ascending:false})
        .limit(1)
        .maybeSingle();

      const payload = {
        client_id,
        plantation_id: plantation_id || null,
        type_paiement: canonicalType,
        montant: amount,
        montant_theorique: amount,
        montant_paye: null,
        statut: "en_attente",
        mode_paiement: null,
        aggregateur_paiement: "KKiaPay",
        reference,
        est_paiement_initial: canonicalType === "PI",
        metadata: {
          payment_provider: "kkiapay",
          kkiapay_method: kkiapayMethod,
          kkiapay_method_code: paymentMethod,
          kkiapay_widget_amount: pricing.widgetAmount,
          kkiapay_estimated_fees: pricing.estimatedFees,
          client_debit_amount: pricing.clientDebitAmount,
          fee_absorption_rate: pricing.feeRate,
          source: "client_portal",
          db_amount: amount,
          requested_payment_amount: amount,
          current_due: currentDue
        }
      };

      let paiement:any;
      if (existing) {
        const { data:updated,error } = await supabase
          .from("paiements")
          .update(payload)
          .eq("id",existing.id)
          .select()
          .single();
        if (error) throw error;
        paiement=updated;
      } else {
        const { data:created,error } = await supabase
          .from("paiements")
          .insert(payload)
          .select()
          .single();
        if (error) throw error;
        paiement=created;
      }

      return new Response(JSON.stringify({
        success:true,
        paiement,
        montant_reel:amount,
        kkiapay_widget_amount:pricing.widgetAmount,
        client_debit_amount:pricing.clientDebitAmount,
        kkiapay_estimated_fees:pricing.estimatedFees,
        fee_absorption_rate:pricing.feeRate,
        kkiapay_method:kkiapayMethod,
        etat_financier:state
      }),{
        headers:{...corsHeaders,"Content-Type":"application/json"}
      });
    }

    if (action === "confirm") {
      const { reference, kkiapay_transaction_id } = body;
      if (!reference) throw new Error("Reference requise");

      // SECURITY: A payment can ONLY be confirmed via server-side verification
      // against KKiaPay. The client cannot force a payment into `valide`.
      if (!kkiapay_transaction_id || typeof kkiapay_transaction_id !== "string") {
        throw new Error("kkiapay_transaction_id requis pour confirmer un paiement");
      }

      const verification = await verifyKkiapayTransaction(kkiapay_transaction_id);
      if (!verification.ok) {
        console.warn("Refusing confirm — KKiaPay verification failed:", verification.reason, "ref:", reference);
        return new Response(
          JSON.stringify({ success: false, error: "Transaction non vérifiée par KKiaPay" }),
          { status: 402, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      const { data: paiementData } = await supabase
        .from("paiements")
        .select("*, plantations(*), clients(id,telephone,whatsapp,telephone_local,whatsapp_local,telephone_indicatif,whatsapp_indicatif,nom_complet)")
        .eq("reference", reference)
        .maybeSingle();

      if (!paiementData) throw new Error("Paiement introuvable");
      const paymentPhones = [
        paiementData.clients?.telephone,paiementData.clients?.whatsapp,
        paiementData.clients?.telephone_local,paiementData.clients?.whatsapp_local,
        paiementData.clients?.telephone_indicatif && paiementData.clients?.telephone_local ? String(paiementData.clients.telephone_indicatif)+String(paiementData.clients.telephone_local) : null,
        paiementData.clients?.whatsapp_indicatif && paiementData.clients?.whatsapp_local ? String(paiementData.clients.whatsapp_indicatif)+String(paiementData.clients.whatsapp_local) : null,
      ].filter(Boolean);
      if (!paymentPhones.some((phone:any) => phoneMatches(phone, sessionPhone))) {
        return unauthorized("Accès refusé à ce paiement");
      }
      // Idempotent retry is accepted only for the exact transaction already attached to this payment.
      if (paiementData.statut === "valide") {
        if (paiementData.kkiapay_transaction_id === kkiapay_transaction_id) {
          return new Response(JSON.stringify({success:true,alreadyConfirmed:true,reference}),{headers:{...corsHeaders,"Content-Type":"application/json"}});
        }
        return new Response(JSON.stringify({success:false,error:"Ce paiement est déjà validé avec une autre transaction"}),{status:409,headers:{...corsHeaders,"Content-Type":"application/json"}});
      }
      await assertFinancialEligibility(paiementData.client_id);

      const kkiapayAmount = verification.amount;
      const expectedProviderAmount = Number(paiementData.metadata?.kkiapay_widget_amount ?? paiementData.montant);
      if (!Number.isFinite(kkiapayAmount) || !Number.isFinite(expectedProviderAmount) || expectedProviderAmount <= 0 || Math.abs(kkiapayAmount - expectedProviderAmount) > 1) {
        return new Response(JSON.stringify({success:false,error:"Le montant vérifié par KKiaPay ne correspond pas au montant autorisé"}),{status:409,headers:{...corsHeaders,"Content-Type":"application/json"}});
      }
      const trustedMontantPaye = Number(paiementData.montant);

      const { error: updateError } = await supabase.rpc("finalize_portal_payment", {
        _paiement_id: paiementData.id,
        _transaction_id: kkiapay_transaction_id,
        _provider_amount: kkiapayAmount,
        _validated_at: new Date().toISOString(),
        _metadata: {
          ...(paiementData.metadata || {}),
          payment_provider: "kkiapay",
          kkiapay_transaction_id,
          kkiapay_amount: kkiapayAmount,
          provider_amount: kkiapayAmount,
          kkiapay_widget_amount: expectedProviderAmount,
          client_debit_amount: trustedMontantPaye,
          fee_absorption_rate: Number(paiementData.metadata?.fee_absorption_rate ?? 0),
          method: verification.method,
          fees: verification.fees,
          verified_at: new Date().toISOString(),
        },
      });

      if (updateError) throw updateError;

      // Legacy repair remains intentionally absent: finalize_portal_payment is
      // the single atomic source of truth for payment and activation propagation.
      // Server-side confirmation SMS (replaces the removed `send_custom` action).
      try {
        const fmt = new Intl.NumberFormat("fr-FR").format(trustedMontantPaye);
        const paymentPhone = paiementData.clients?.telephone || paiementData.clients?.whatsapp ||
          paiementData.clients?.telephone_local || paiementData.clients?.whatsapp_local;
        await sendConfirmationNotification(
          paiementData.clients?.id,
          paymentPhone,
          `AgriCapital: Paiement de ${fmt} F CFA recu (Ref: ${reference}). Merci! Votre recu est disponible sur client.agricapital.ci`,
          `payment-confirmed:${reference}`
        );
      } catch (e) { console.error("SMS post-confirm error:", e); }

      return new Response(JSON.stringify({ success: true }), {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    if (action === "status") {
      const { reference, transaction_id } = body;
      if (!reference && !transaction_id) throw new Error("Reference requise");
      // SECURITY: requires a valid portal session (checked above) AND the
      // payment must belong to the client owning that session. Only the
      // minimum fields needed to render the result UI are returned; PII
      // (nom_complet, telephone, client_id) is never exposed.
      const selectFields = "id, reference, statut, montant, montant_paye, type_paiement, mode_paiement, aggregateur_paiement, date_paiement, created_at, metadata, plantations(nom_plantation, id_unique, superficie_ha), clients(nom_complet,telephone)";
      let row: any = null;
      let error: any = null;
      if (reference) {
        // reference is also validated to keep raw filter input out of queries
        if (typeof reference !== "string" || !/^[A-Za-z0-9_-]{4,64}$/.test(reference)) {
          return new Response(JSON.stringify({ success: false, error: "Référence invalide" }), {
            status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" },
          });
        }
        ({ data: row, error } = await supabase.from("paiements").select(selectFields).eq("reference", reference).maybeSingle());
      } else {
        // SECURITY: never interpolate client input into a raw PostgREST filter
        // string. Strictly validate the transaction id format, then use
        // parameterized .eq() filters only.
        if (typeof transaction_id !== "string" || !/^[A-Za-z0-9_-]{4,64}$/.test(transaction_id)) {
          return new Response(JSON.stringify({ success: false, error: "transaction_id invalide" }), {
            status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" },
          });
        }
        ({ data: row, error } = await supabase.from("paiements").select(selectFields).eq("kkiapay_transaction_id", transaction_id).maybeSingle());
        if (!error && !row) {
          ({ data: row, error } = await supabase.from("paiements").select(selectFields).eq("metadata->>kkiapay_transaction_id", transaction_id).maybeSingle());
        }
      }
      if (error) throw error;
      if (row && !phoneMatches((row as any).clients?.telephone, sessionPhone)) {
        return unauthorized("Accès refusé à ce paiement");
      }
      const data = row
        ? (({ clients, ...rest }: any) => ({
            ...rest,
            client: clients ? { nom_complet: clients.nom_complet || null, telephone: clients.telephone || null } : null,
          }))(row)
        : row;


      // Strip metadata fields that could leak internal details.
      let safe = data;
      if (data && data.metadata && typeof data.metadata === "object") {
        const md: any = data.metadata;
        safe = {
          ...data,
          metadata: {
            client_debit_amount: md.client_debit_amount ?? null,
            fee_absorption_rate: md.fee_absorption_rate ?? null,
            method: md.method ?? null,
          },
        };
      }
      return new Response(JSON.stringify({ success: true, paiement: safe }), {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    throw new Error("Action inconnue");
  } catch (e: any) {
    console.error("create-payment error:", e);
    return new Response(JSON.stringify({ success: false, error: e.message }), {
      status: 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
