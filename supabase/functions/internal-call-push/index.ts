import { createClient } from "https://esm.sh/@supabase/supabase-js@2.75.0";
import webpush from "npm:web-push@3.6.7";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
});

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  if (req.method !== "POST") return json({ ok: false, error: "POST requis." }, 405);

  const authorization = req.headers.get("Authorization") || "";
  if (!authorization.startsWith("Bearer ")) return json({ ok: false, error: "Authentification requise." }, 401);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) return json({ ok: false, error: "Configuration serveur absente." }, 500);

  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  try {
    const token = authorization.slice(7);
    const { data: authData, error: authError } = await admin.auth.getUser(token);
    if (authError || !authData.user) return json({ ok: false, error: "Session invalide." }, 401);

    const body = await req.json().catch(() => ({}));
    const messageId = String(body?.message_id || "");
    if (!messageId) return json({ ok: false, error: "message_id requis." }, 400);

    const { data: sender, error: senderError } = await admin.from("profiles")
      .select("id,nom_complet,photo_url").eq("user_id", authData.user.id).maybeSingle();
    if (senderError || !sender) return json({ ok: false, error: "Profil collaborateur introuvable." }, 403);

    const { data: message, error: messageError } = await admin.from("internal_messages")
      .select("id,conversation_id,sender_profile_id,body")
      .eq("id", messageId).maybeSingle();
    if (messageError || !message || message.sender_profile_id !== sender.id) {
      return json({ ok: false, error: "Appel non autorisé." }, 403);
    }
    const roomId = message.body.match(/AGRICAPITAL_CALL_ROOM:([a-zA-Z0-9-]+)/)?.[1];
    const callType = /AGRICAPITAL_CALL_TYPE:video/.test(message.body) ? "video" : "audio";
    if (!roomId) return json({ ok: false, error: "Identifiant d’appel invalide." }, 400);

    const { data: members, error: membersError } = await admin.from("internal_conversation_members")
      .select("profile_id").eq("conversation_id", message.conversation_id).neq("profile_id", sender.id);
    if (membersError) throw membersError;
    const memberIds = Array.from(new Set((members || []).map((row: any) => row.profile_id).filter(Boolean)));
    if (!memberIds.length) return json({ ok: true, sent: 0, skipped: "no_recipients" });

    const { data: recipients, error: recipientsError } = await admin.from("profiles")
      .select("id,user_id,actif").in("id", memberIds).not("user_id", "is", null);
    if (recipientsError) throw recipientsError;
    const recipientUserIds = (recipients || []).filter((row: any) => row.actif !== false && row.user_id).map((row: any) => row.user_id);
    if (!recipientUserIds.length) return json({ ok: true, sent: 0, skipped: "no_active_accounts" });

    const { data: notifications, error: notificationsError } = await admin.from("notifications")
      .select("id,user_id,title,message,data,dedupe_key")
      .eq("type", "internal_call_incoming")
      .eq("data->>message_id", messageId);
    if (notificationsError) throw notificationsError;
    if (!notifications?.length) return json({ ok: true, sent: 0, skipped: "notification_not_ready" });

    const { data: subscriptions, error: subscriptionsError } = await admin.from("push_subscriptions")
      .select("id,user_id,endpoint,p256dh,auth")
      .in("user_id", recipientUserIds).eq("active", true);
    if (subscriptionsError) throw subscriptionsError;
    if (!subscriptions?.length) return json({ ok: true, sent: 0, skipped: "no_subscriptions" });

    const { data: vapid, error: vapidError } = await admin.rpc("notification_vapid_config");
    if (vapidError || !vapid?.public_key || !vapid?.private_key) {
      return json({ ok: false, error: "Configuration Web Push/VAPID indisponible." }, 503);
    }
    webpush.setVapidDetails(vapid.subject || "mailto:contact@agricapital.ci", vapid.public_key, vapid.private_key);

    const notificationByUser = new Map((notifications || []).map((item: any) => [item.user_id, item]));
    let sent = 0;
    const deliveredNotificationIds = new Set<string>();
    for (const subscription of subscriptions || []) {
      const notification: any = notificationByUser.get(subscription.user_id);
      if (!notification) continue;
      const route = "/messages?module=messages&conversation=" + encodeURIComponent(message.conversation_id) +
        "&call_room_id=" + encodeURIComponent(roomId) + "&call_type=" + callType + "&caller=" + encodeURIComponent(sender.nom_complet || "Collaborateur");
      const data = {
        ...(notification.data || {}),
        route,
        call_room_id: roomId,
        call_type: callType,
        conversation_id: message.conversation_id,
        caller_name: sender.nom_complet || "Collaborateur",
        caller_profile_id: sender.id,
        caller_photo_url: sender.photo_url || null,
      };
      try {
        await webpush.sendNotification(
          { endpoint: subscription.endpoint, keys: { p256dh: subscription.p256dh, auth: subscription.auth } },
          JSON.stringify({
            notificationId: notification.id,
            title: "Appel de " + (sender.nom_complet || "Collaborateur"),
            caller_name: sender.nom_complet || "Collaborateur",
            caller_photo_url: sender.photo_url || null,
            body: callType === "video" ? "Appel vidéo entrant — touchez pour répondre." : "Appel audio entrant — touchez pour répondre.",
            type: "internal_call_incoming",
            tag: notification.dedupe_key || notification.id,
            url: route,
            data,
          }),
          { TTL: 120, urgency: "high" },
        );
        sent++;
        deliveredNotificationIds.add(notification.id);
      } catch (error: any) {
        const statusCode = Number(error?.statusCode || error?.status || 0);
        if (statusCode === 404 || statusCode === 410) {
          await admin.from("push_subscriptions").update({ active: false, updated_at: new Date().toISOString() }).eq("id", subscription.id);
        }
        console.warn("[internal-call-push] delivery failed", { statusCode, subscriptionId: subscription.id });
      }
    }

    // Empêche le passage du cron de renvoyer les mêmes alertes après la livraison immédiate.
    if (deliveredNotificationIds.size) {
      await admin.from("notification_event_outbox")
        .update({ statut: "traite", processed_at: new Date().toISOString(), claimed_at: null, derniere_erreur: null })
        .in("context->>notification_id", Array.from(deliveredNotificationIds))
        .eq("event_code", "notification_push").eq("statut", "en_attente");
    }
    return json({ ok: true, sent, recipients: recipientUserIds.length });
  } catch (error) {
    console.error("[internal-call-push]", error);
    return json({ ok: false, error: error instanceof Error ? error.message : "Erreur serveur." }, 500);
  }
});
