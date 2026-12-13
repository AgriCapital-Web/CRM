import { useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from './useAuth';
import { useToast } from './use-toast';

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
  const seenIds = useRef<Set<string>>(new Set());
  const audioContextRef = useRef<AudioContext | null>(null);
  const playNotificationSignal = async () => {
    try {
      if (!audioContextRef.current) {
        const AudioContextClass = window.AudioContext || (window as any).webkitAudioContext;
        if (AudioContextClass) audioContextRef.current = new AudioContextClass();
      }
      const audio = audioContextRef.current;
      if (!audio) return;
      if (audio.state === "suspended") await audio.resume();
      const playTone = (frequency: number, startAt: number, duration: number) => {
        const oscillator = audio.createOscillator();
        const gain = audio.createGain();
        oscillator.type = "sine";
        oscillator.frequency.value = frequency;
        gain.gain.setValueAtTime(0.0001, startAt);
        gain.gain.exponentialRampToValueAtTime(0.085, startAt + 0.018);
        gain.gain.exponentialRampToValueAtTime(0.0001, startAt + duration);
        oscillator.connect(gain);
        gain.connect(audio.destination);
        oscillator.start(startAt);
        oscillator.stop(startAt + duration + 0.02);
      };
      const start = audio.currentTime + 0.015;
      playTone(880, start, 0.14);
      playTone(660, start + 0.19, 0.16);
    } catch { /* Le navigateur peut bloquer l'audio tant qu'aucune interaction n'a eu lieu. */ }
  };

  useEffect(() => {
    const unlockAudio = () => {
      try {
        if (!audioContextRef.current) {
          const AudioContextClass = window.AudioContext || (window as any).webkitAudioContext;
          if (AudioContextClass) audioContextRef.current = new AudioContextClass();
        }
        if (audioContextRef.current?.state === "suspended") void audioContextRef.current.resume().catch(() => undefined);
      } catch { /* Le navigateur peut ne pas proposer de contexte audio. */ }
    };
    window.addEventListener("pointerdown", unlockAudio, { once: true });
    window.addEventListener("keydown", unlockAudio, { once: true });
    return () => {
      window.removeEventListener("pointerdown", unlockAudio);
      window.removeEventListener("keydown", unlockAudio);
      if (audioContextRef.current) void audioContextRef.current.close().catch(() => undefined);
      audioContextRef.current = null;
    };
  }, []);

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
          if (String(newNotification.type || "").toLowerCase() === "internal_call_incoming") {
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
            // Signal bref à l'arrivée d'une notification lorsque l'application est active.
            try {
              if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") navigator.vibrate([160, 70, 160]);
            } catch { /* Certains navigateurs ou appareils ne prennent pas en charge la vibration. */ }
            void playNotificationSignal();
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
    const { data, error } = await (supabase as any)
      .from('notifications')
      .update({ read: true })
      .eq('id', notificationId)
      .eq('user_id', user.id)
      .or('read.eq.false,read.is.null')
      .select('id');

    if (error) {
      console.error('Error marking notification as read:', error);
      return;
    }

    setNotifications(prev => prev.map(n => n.id === notificationId ? { ...n, read: true } : n));
    if ((data || []).length > 0) setUnreadCount(prev => Math.max(0, prev - 1));
    else void fetchNotifications();
  };

  const markAllAsRead = async () => {
    if (!user) return;

    const { error } = await (supabase as any)
      .from('notifications')
      .update({ read: true })
      .eq('user_id', user.id)
      .or('read.eq.false,read.is.null');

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
      const internalRoute = typeof route === "string" && route.startsWith("/") && !route.startsWith("/connect")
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
