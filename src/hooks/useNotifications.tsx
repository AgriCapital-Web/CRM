import { useEffect, useRef, useState } from 'react';
import { useLocation, useNavigate } from 'react-router-dom';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from './useAuth';
import { useToast } from './use-toast';
import { playIncomingMessageAlert, unlockNotificationFeedback } from '@/lib/notificationFeedback';

// Module-level registry shared by desktop/mobile notification centers.
const realtimeSideEffectsSeen = new Map<string, number>();
const claimRealtimeSideEffect = (id: string) => {
  const now = Date.now();
  for (const [key, timestamp] of realtimeSideEffectsSeen) if (now - timestamp > 30000) realtimeSideEffectsSeen.delete(key);
  if (realtimeSideEffectsSeen.has(id)) return false;
  realtimeSideEffectsSeen.set(id, now); return true;
};

export interface Notification {
  id: string;
  type: string;
  title: string;
  message: string;
  data?: any;
  read: boolean;
  created_at: string;
}

export const useNotifications = () => {
  const [notifications, setNotifications] = useState<Notification[]>([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const { user } = useAuth();
  const { toast } = useToast();
  const navigate = useNavigate();
  const location = useLocation();
  const seenIds = useRef<Set<string>>(new Set());
  // Keep the installed PWA icon badge synchronized with the unread notification count.
  useEffect(() => {
    const badgeNavigator = navigator as Navigator & { setAppBadge?: (count?: number) => Promise<void>; clearAppBadge?: () => Promise<void> };
    if (typeof badgeNavigator.setAppBadge !== "function") return;
    if (unreadCount > 0) void badgeNavigator.setAppBadge(unreadCount).catch(() => undefined);
    else if (typeof badgeNavigator.clearAppBadge === "function") void badgeNavigator.clearAppBadge().catch(() => undefined);
  }, [unreadCount]);

  const fetchNotifications = async () => {
    if (!user) return;

    try {
      const [{ data, error }, { count: unreadTotal, error: countError }] = await Promise.all([
        (supabase as any).from('notifications')
          .select('*')
          .eq('user_id', user.id)
          .order('created_at', { ascending: false })
          .limit(50),
        (supabase as any).from('notifications')
          .select('id', { count: 'exact', head: true })
          .eq('user_id', user.id)
          .or('read.eq.false,read.is.null'),
      ]);

      if (error) {
        console.error('Error fetching notifications:', error);
        return;
      }

      const rows = (data as Notification[]) || [];
      seenIds.current = new Set(rows.map(n => n.id));
      setNotifications(rows);
      setUnreadCount(countError ? rows.filter((n: Notification) => !n.read).length : (unreadTotal || 0));
    } catch (error) {
      console.error('Error:', error);
    }
  };

  useEffect(() => {
    if (!user) return;
    unlockNotificationFeedback();

    fetchNotifications();

    // Subscribe to realtime notifications
    // Subscribe to realtime notifications (unique channel per hook instance:
    // plusieurs NotificationCenter peuvent être montés simultanément - sidebar + sheet mobile)
    const channel = supabase
      .channel(`notifications-changes-${user.id}-${Math.random().toString(36).slice(2)}`)
      .on(
        'postgres_changes',
        {
          event: 'INSERT',
          schema: 'public',
          table: 'notifications',
          filter: `user_id=eq.${user.id}`
        },
        (payload) => {
          const newNotification = payload.new as Notification;
          if (seenIds.current.has(newNotification.id)) return;
          seenIds.current.add(newNotification.id);
          const notificationType = String(newNotification.type || "").toLowerCase();
          if (document.visibilityState === "visible" && notificationType !== "internal_call_incoming" && notificationType.includes("message")) {
            const messageId = newNotification.data?.message_id || newNotification.id;
            playIncomingMessageAlert("message:" + String(messageId));
          }
          if (notificationType === "internal_call_incoming") {
            const data = newNotification.data || {};
            if (data.call_room_id) {
              window.dispatchEvent(new CustomEvent("agricapital:incoming-call", {
                detail: { roomId: data.call_room_id, conversationId: data.conversation_id, callType: data.call_type, callerName: data.caller_name },
              }));
            }
          }
          setNotifications(prev => [newNotification, ...prev.filter(n => n.id !== newNotification.id)]);
          setUnreadCount(prev => prev + (newNotification.read ? 0 : 1));
          
          // Le layout CRM monte le centre de notifications dans les vues desktop et mobile.
          // Les deux abonnements reçoivent le même INSERT : une seule instance doit déclencher
          // les effets visibles (toast / notification navigateur), sinon l'utilisateur voit un doublon.
          if (claimRealtimeSideEffect(`${user.id}:${newNotification.id}`) && document.visibilityState === "visible") {
            // The service worker displays the server Web Push when the app is in
            // the background. Realtime only displays the in-app toast, so one
            // event can never create both a browser notification and a toast-driven push.
            toast({ title: newNotification.title, description: newNotification.message });
          }
        }
      )
      .on(
        'postgres_changes',
        {
          event: 'UPDATE',
          schema: 'public',
          table: 'notifications',
          filter: `user_id=eq.${user.id}`
        },
        (payload) => {
          setNotifications(prev => 
            prev.map(n => n.id === payload.new.id ? payload.new as Notification : n)
          );
          fetchNotifications(); // Refresh to update unread count
        }
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [user]);

  const markAsRead = async (notificationId: string) => {
    if (!user) return;
    const wasUnread = notifications.some(item => item.id === notificationId && !item.read);
    // Mise à jour immédiate de la cloche et de la ligne, sans attendre le réseau.
    setNotifications(prev => prev.map(item => item.id === notificationId ? { ...item, read: true } : item));
    if (wasUnread) setUnreadCount(prev => Math.max(0, prev - 1));
    const { error } = await (supabase as any)
      .rpc('mark_notification_read', { p_notification_id: notificationId });
    if (error) {
      console.error('Error marking notification as read:', error);
      // Re-synchroniser l'état serveur en cas d'échec.
      void fetchNotifications();
    }
  };

  // Sync the database read state when a native push notification is clicked.
  useEffect(() => {
    if (!user || !("serviceWorker" in navigator)) return;
    const handleServiceWorkerMessage = (event: MessageEvent) => {
      if (event.data?.type !== "OPEN_NOTIFICATION") return;
      const notificationId = event.data?.notificationId || event.data?.data?.notificationId || event.data?.data?.notification_id;
      const target = event.data?.target || event.data?.data?.url || event.data?.data?.route;
      if (typeof target === "string" && target.startsWith("/")) navigate(target);
      if (!notificationId) return;
      void (async () => {
        if (event.data?.data?.source === "workspace_notifications") {
          const { error } = await (supabase as any).from("workspace_notifications").update({ read_at: new Date().toISOString() }).eq("id", String(notificationId));
          if (error) console.error("Error marking workspace push as read:", error);
          return;
        }
        const { data, error } = await (supabase as any).rpc("mark_notification_read", { p_notification_id: String(notificationId) });
        if (error) { console.error("Error marking push notification as read:", error); return; }
        setNotifications(prev => prev.map(item => item.id === String(notificationId) ? { ...item, read: true } : item));
        if (Number(data || 0) > 0) setUnreadCount(prev => Math.max(0, prev - 1));
        else void fetchNotifications();
      })();
    };
    navigator.serviceWorker.addEventListener("message", handleServiceWorkerMessage);
    return () => navigator.serviceWorker.removeEventListener("message", handleServiceWorkerMessage);
  }, [user?.id]);

  // Une notification devient lue si l'utilisateur ouvre directement sa cible
  // depuis le menu du CRM, même sans cliquer sur la notification push.
  useEffect(() => {
    if (!user?.id) return;
    let active = true;
    const matchesCurrentTarget = (routeValue: unknown) => {
      if (typeof routeValue !== "string" || !routeValue.startsWith("/")) return false;
      try {
        const target = new URL(routeValue, window.location.origin);
        const current = new URL(location.pathname + location.search, window.location.origin);
        if (target.origin !== current.origin || target.pathname !== current.pathname) return false;
        if (target.searchParams.toString().length === 0 && target.pathname.split("/").filter(Boolean).length < 2) return false;
        for (const [key, value] of target.searchParams.entries()) if (current.searchParams.get(key) !== value) return false;
        return true;
      } catch { return false; }
    };
    void (async () => {
      const { data: rows, error } = await (supabase as any).from("notifications").select("id,data")
        .eq("user_id", user.id).or("read.eq.false,read.is.null").limit(100);
      if (!active || error) return;
      const matchedIds = (rows || []).filter((row: any) => matchesCurrentTarget(row.data?.route)).map((row: any) => String(row.id));
      if (matchedIds.length) {
        const results = await Promise.all(matchedIds.map((id: string) => (supabase as any).rpc("mark_notification_read", { p_notification_id: id })));
        if (!active) return;
        const changed = results.reduce((count: number, result: any) => count + (result.error ? 0 : Number(result.data || 0)), 0);
        if (changed) {
          const matched = new Set(matchedIds);
          setNotifications(prev => prev.map(item => matched.has(item.id) ? { ...item, read: true } : item));
          setUnreadCount(prev => Math.max(0, prev - changed));
          if ("serviceWorker" in navigator) {
            const close = (id: string) => navigator.serviceWorker.controller?.postMessage({ type: "CLOSE_NOTIFICATION", notificationId: id });
            matchedIds.forEach(close);
          }
        }
      }
      const { data: profile } = await (supabase as any).from("profiles").select("id").eq("user_id", user.id).maybeSingle();
      if (!active || !profile?.id) return;
      const { data: workspaceRows, error: workspaceError } = await (supabase as any).from("workspace_notifications")
        .select("id,target_path").eq("recipient_profile_id", profile.id).is("read_at", null).limit(100);
      if (!active || workspaceError) return;
      const workspaceIds = (workspaceRows || []).filter((row: any) => matchesCurrentTarget(row.target_path)).map((row: any) => row.id);
      if (workspaceIds.length) {
        const { error: updateError } = await (supabase as any).from("workspace_notifications")
          .update({ read_at: new Date().toISOString() }).in("id", workspaceIds);
        if (updateError) console.error("Erreur de lecture automatique des notifications de l'espace", updateError);
        else if ("serviceWorker" in navigator) workspaceIds.forEach((id: string) => navigator.serviceWorker.controller?.postMessage({ type: "CLOSE_NOTIFICATION", notificationId: id }));
      }
    })().catch(error => console.error("Lecture automatique des notifications", error));
    return () => { active = false; };
  }, [user?.id, location.pathname, location.search]);

  const markAllAsRead = async () => {
    if (!user) return;

    const { error } = await (supabase as any)
      .rpc('mark_all_notifications_read');

    if (error) {
      console.error('Error marking all as read:', error);
      return;
    }

    setNotifications(prev => prev.map(n => ({ ...n, read: true })));
    setUnreadCount(0);
  };

  const openNotification = (notification: Notification) => {
    if (!notification.read) void markAsRead(notification.id);
    const data = notification.data || {};
    const route = data.route;
    const ticketId = data.ticket_id;
    const clientId = data.client_id || data.clientId || data.client?.id || data.sender_client_id;
    const type = String(notification.type || "").toLowerCase();
    const title = String(notification.title || "").toLowerCase();
    const message = String(notification.message || "").toLowerCase();
    const routeIsMessaging = String(route || "").toLowerCase().includes("messagerie");
    const isMessageNotification = type.includes("message") || routeIsMessaging ||
      data.source === "portail_messages" || title.includes("message") || message.includes("message");
    const conversationId = data.conversation_id || data.conversationId;
    const callRoomId = data.call_room_id || data.callRoomId;
    // Les messages clients appartiennent au module Messagerie client,
    // jamais au module de conversations internes.
    if (isMessageNotification && clientId) {
      navigate(`/messagerie?client=${encodeURIComponent(String(clientId))}`);
      return;
    }
    if (conversationId) {
      const params = new URLSearchParams({ module: "messages", conversation: String(conversationId) });
      if (callRoomId) params.set("call_room_id", String(callRoomId));
      const internalRoute = typeof route === "string" && route.startsWith("/") && (route === "/messages" || route.startsWith("/messages?"))
        ? route
        : `/messages?${params.toString()}`;
      navigate(internalRoute);
      return;
    }
    if (route) navigate(ticketId ? `${route}?ticket=${ticketId}` : route);
  };

  return {
    notifications,
    unreadCount,
    markAsRead,
    markAllAsRead,
    openNotification,
    refetch: fetchNotifications
  };
};
