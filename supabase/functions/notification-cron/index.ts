import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "POST requis" }), { status: 405, headers: { "Content-Type": "application/json" } });
  }

  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(url, serviceKey);

  // This endpoint processes notification and account-provisioning queues with
  // service-role privileges. It must only be callable by the scheduled job.
  const suppliedSecret = req.headers.get("x-agricapital-automation-secret");
  let internalAuthorized = false;
  let vaultSecret: string | null = null;
  if (suppliedSecret) {
    const configuredSecret = Deno.env.get("NOTIFICATION_CRON_SECRET");
    if (configuredSecret && suppliedSecret === configuredSecret) {
      internalAuthorized = true;
    } else {
      const { data: expectedSecret, error: secretError } = await admin.rpc("notification_get_internal_secret");
      vaultSecret = !secretError && typeof expectedSecret === "string" ? expectedSecret : null;
      internalAuthorized = Boolean(vaultSecret && suppliedSecret === vaultSecret);
    }
  }
  if (!internalAuthorized) {
    return new Response(JSON.stringify({ ok: false, error: "Non autorisé" }), {
      status: 401,
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  }

  try {
    const { data: lock } = await admin.from("notification_cron_state")
      .update({ last_run_at: new Date().toISOString() })
      .eq("id", true)
      .or("last_run_at.is.null,last_run_at.lt." + new Date(Date.now() - 45 * 1000).toISOString())
      .select("id")
      .maybeSingle();

    if (!lock) return new Response(JSON.stringify({ ok: true, skipped: "lock" }), { headers: { "Content-Type": "application/json" } });

    // Nettoyage quotidien des anciens dépôts temporaires non rattachés à une demande.
    // Les dossiers de signature électronique sont conservés pour permettre une reprise
    // administrative lorsqu'une demande a été interrompue après son enregistrement.
    let storageCleanup: Record<string, unknown> = { skipped: "already_run_today" };
    const { data: cleanupState } = await admin.from("notification_cron_state")
      .select("last_storage_cleanup_at")
      .eq("id", true)
      .maybeSingle();
    const cleanupDue = !cleanupState?.last_storage_cleanup_at
      || new Date(cleanupState.last_storage_cleanup_at).getTime() < Date.now() - 24 * 60 * 60 * 1000;
    if (cleanupDue) {
      let cleanupOk = true;
      let removedFiles = 0;
      let removedRateLimits = 0;
      try {
        const { data: requests, error: requestsError } = await admin.from("account_requests")
          .select("photo_url,piece_identite_recto_url,piece_identite_verso_url,signed_contract_url");
        if (requestsError) throw requestsError;
        const referenced = new Set<string>();
        for (const request of requests || []) {
          for (const value of [request.photo_url, request.piece_identite_recto_url, request.piece_identite_verso_url, request.signed_contract_url]) {
            if (typeof value === "string" && value) referenced.add(value);
          }
        }
        const cutoff = Date.now() - 7 * 24 * 60 * 60 * 1000;
        const folders = ["pending/profile", "pending/identity_front", "pending/identity_back", "pending/signed_contract"];
        const candidates: string[] = [];
        for (const folder of folders) {
          const { data: objects, error: listError } = await admin.storage.from("account-request-photos")
            .list(folder, { limit: 1000, sortBy: { column: "created_at", order: "asc" } });
          if (listError) throw listError;
          for (const object of objects || []) {
            const path = folder + "/" + object.name;
            const createdAt = object.created_at ? new Date(object.created_at).getTime() : Date.now();
            if (object.id && createdAt < cutoff && !referenced.has(path)) candidates.push(path);
          }
        }
        // Ancien format racine « pending/<uuid>.<ext> », abandonné par le formulaire actuel.
        const { data: legacyObjects, error: legacyListError } = await admin.storage.from("account-request-photos")
          .list("pending", { limit: 1000, sortBy: { column: "created_at", order: "asc" });
        if (legacyListError) throw legacyListError;
        for (const object of legacyObjects || []) {
          const path = "pending/" + object.name;
          const createdAt = object.created_at ? new Date(object.created_at).getTime() : Date.now();
          if (object.id && /^[a-f0-9-]+\\.(jpg|jpeg|png|webp|pdf)$/i.test(object.name)
            && createdAt < cutoff && !referenced.has(path)) candidates.push(path);
        }
        if (candidates.length) {
          const { error: removeError } = await admin.storage.from("account-request-photos").remove(candidates);
          if (removeError) throw removeError;
          removedFiles = candidates.length;
        }
        const { data: expiredLimits, error: limitsError } = await admin.from("rate_limits")
          .delete()
          .lt("first_attempt_at", new Date(cutoff).toISOString())
          .select("id");
        if (limitsError) throw limitsError;
        removedRateLimits = (expiredLimits || []).length;
        const { error: markError } = await admin.from("notification_cron_state")
          .update({ last_storage_cleanup_at: new Date().toISOString() })
          .eq("id", true);
        if (markError) throw markError;
        storageCleanup = { skipped: false, removed_files: removedFiles, removed_expired_rate_limits: removedRateLimits };
      } catch (cleanupError) {
        cleanupOk = false;
        storageCleanup = { skipped: false, error: cleanupError instanceof Error ? cleanupError.message : String(cleanupError) };
        console.warn("[notification-cron] nettoyage stockage temporaire non terminé", cleanupError);
      }
    }

    const call = async (body: unknown) => {
      const response = await fetch(url + "/functions/v1/notification-dispatch", {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-agricapital-automation-secret": serviceKey },
        body: JSON.stringify(body),
      });
      const payload = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(payload.error || "notification-dispatch " + response.status);
      return payload;
    };

    const scheduled = await call({ mode: "run_automations" });
    const scheduledCampaigns = await call({ mode: "run_scheduled_campaigns" });

    // Distribuer également les notifications de l'espace collaboratif.
    // Le service utilise le même secret interne stocké dans Vault.
    let workspacePush: Record<string, unknown> = { ok: false, skipped: "secret_indisponible" };
    // Reuse the Vault secret already fetched for cron authentication. This avoids
    // a second PostgREST round-trip on every minute while preserving the same check.
    let workspacePushSecret = vaultSecret;
    if (!workspacePushSecret) {
      const { data, error } = await admin.rpc("notification_get_internal_secret");
      workspacePushSecret = !error && typeof data === "string" ? data : null;
    }
    if (workspacePushSecret) {
      try {
        const pushResponse = await fetch(url + "/functions/v1/workspace-push-dispatch", {
          method: "POST",
          headers: { "Content-Type": "application/json", "x-agricapital-automation-secret": workspacePushSecret },
          body: "{}",
        });
        const pushPayload = await pushResponse.json().catch(() => ({}));
        workspacePush = { ...pushPayload, http_status: pushResponse.status };
        if (!pushResponse.ok) console.error("[notification-cron] workspace push dispatch failed", pushResponse.status);
      } catch (pushError) {
        workspacePush = { ok: false, error: pushError instanceof Error ? pushError.message : String(pushError) };
        console.error("[notification-cron] workspace push dispatch error", pushError);
      }
    }

    const { data: pendingAccounts, error: pendingAccountsError } = await admin.from("client_account_provision_outbox")
      .select("id,client_id,tentatives")
      .eq("statut", "en_attente")
      .order("created_at")
      .limit(20);
    if (pendingAccountsError) throw pendingAccountsError;
    const { data: accounts, error: accountClaimError } = pendingAccounts?.length
      ? await admin.from("client_account_provision_outbox")
          .update({ statut: "en_cours", claimed_at: new Date().toISOString() })
          .in("id", pendingAccounts.map((item) => item.id))
          .eq("statut", "en_attente")
          .select("id,client_id,tentatives")
      : { data: [], error: null };
    if (accountClaimError) throw accountClaimError;

    const accountResults = [];
    for (const account of accounts || []) {
      try {
        const response = await fetch(url + "/functions/v1/provision-client-account", {
          method: "POST",
          headers: { "Content-Type": "application/json", "x-agricapital-account-secret": serviceKey },
          body: JSON.stringify({ client_id: account.client_id }),
        });
        const payload = await response.json().catch(() => ({}));
        if (!response.ok || !payload.success) throw new Error(payload.error || "Provisionnement HTTP " + response.status);
        await admin.from("client_account_provision_outbox").update({
          statut: "traite", processed_at: new Date().toISOString(), claimed_at: null, tentatives: (account.tentatives || 0) + 1, derniere_erreur: null,
        }).eq("id", account.id).eq("statut", "en_cours");
        accountResults.push({ id: account.id, ok: true, user_id: payload.user_id || null });
      } catch (error) {
        await admin.from("client_account_provision_outbox").update({
          statut: "echoue",
          tentatives: (account.tentatives || 0) + 1,
          derniere_erreur: error instanceof Error ? error.message : String(error),
        }).eq("id", account.id).eq("statut", "en_cours");
        accountResults.push({ id: account.id, ok: false, error: error instanceof Error ? error.message : String(error) });
      }
    }

    const { data: pendingEvents, error: pendingEventsError } = await admin.from("notification_event_outbox")
      .select("id,event_code,context,tentatives")
      .eq("statut", "en_attente")
      .order("created_at")
      .limit(20);
    if (pendingEventsError) throw pendingEventsError;
    const { data: events, error: eventClaimError } = pendingEvents?.length
      ? await admin.from("notification_event_outbox")
          .update({ statut: "en_cours", claimed_at: new Date().toISOString() })
          .in("id", pendingEvents.map((item) => item.id))
          .eq("statut", "en_attente")
          .select("id,event_code,context,tentatives")
      : { data: [], error: null };
    if (eventClaimError) throw eventClaimError;

    const results = [];
    if ((events || []).length) {
      try {
        const payload = await call({
          mode: "events",
          events: (events || []).map((event) => ({
            id: event.id,
            event_code: event.event_code,
            context: event.context || {},
          })),
        });
        const byId = new Map((payload.results || []).map((item: { id: string; ok: boolean; error?: string }) => [item.id, item]));
        for (const event of events || []) {
          const result = byId.get(event.id);
          if (result?.ok) {
            await admin.from("notification_event_outbox").update({
              statut: "traite",
              processed_at: new Date().toISOString(),
              claimed_at: null,
              tentatives: (event.tentatives || 0) + 1,
              derniere_erreur: null,
            }).eq("id", event.id).eq("statut", "en_cours");
            results.push({ id: event.id, ok: true });
          } else {
            const error = result?.error || "notification-dispatch batch failed";
            await admin.from("notification_event_outbox").update({
              statut: "echoue",
              tentatives: (event.tentatives || 0) + 1,
              derniere_erreur: error,
            }).eq("id", event.id).eq("statut", "en_cours");
            results.push({ id: event.id, ok: false, error });
          }
        }
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        for (const event of events || []) {
          await admin.from("notification_event_outbox").update({
            statut: (event.tentatives || 0) >= 4 ? "echoue" : "en_attente",
            tentatives: (event.tentatives || 0) + 1,
            derniere_erreur: message,
          }).eq("id", event.id).eq("statut", "en_cours");
          results.push({ id: event.id, ok: false, error: message });
        }
      }
    }

    return new Response(JSON.stringify({ ok: true, scheduled, scheduledCampaigns, workspacePush, accounts: accountResults, outbox: results, storageCleanup }), { headers: { "Content-Type": "application/json" } });
  } catch (error) {
    console.error(error);
    return new Response(JSON.stringify({ ok: false, error: error instanceof Error ? error.message : String(error) }), { status: 500, headers: { "Content-Type": "application/json" } });
  }
});