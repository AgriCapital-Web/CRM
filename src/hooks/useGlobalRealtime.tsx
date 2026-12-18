import { useEffect } from 'react';
import { invalidateOnlineReadCacheForTable, clearOnlineReadCache } from '@/lib/offlineHttp';
import { supabase } from '@/integrations/supabase/client';

/**
 * Un seul canal Supabase regroupe les changements métier.
 * Les événements invalident seulement le cache de la table concernée ;
 * ils ne déclenchent jamais un rechargement global des pages.
 */
// Le canal global reste limité aux données transversales indispensables.
// Les autres tables sont suivies à la demande par les pages qui les utilisent.
const TABLES = [
  'paiements',
  'clients',
  'notifications',
  'profiles',
  'user_roles',
  'role_permissions',
  'user_permission_overrides',
  'app_permissions',
];

let lastRealtimeWarningAt = 0;

export const useGlobalRealtime = (enabled = true) => {
  useEffect(() => {
    if (!enabled) return;
    let channel: ReturnType<typeof supabase.channel> | null = null;
    let refreshTimer: ReturnType<typeof setTimeout> | undefined;

    const pendingTables = new Set<string>();
    const scheduleRefresh = (table: string) => {
      pendingTables.add(table);
      if (refreshTimer) clearTimeout(refreshTimer);
      refreshTimer = setTimeout(() => {
        refreshTimer = undefined;
        for (const changedTable of pendingTables) {
          invalidateOnlineReadCacheForTable(changedTable);
        }
        pendingTables.clear();
      }, 400);
    };

    const unsubscribe = () => {
      if (channel) void supabase.removeChannel(channel);
      channel = null;
    };

    const subscribe = () => {
      if (!navigator.onLine || channel) return;
      let next = supabase.channel('global-crm-realtime');
      for (const table of TABLES) {
        next = next.on(
          'postgres_changes',
          { event: '*', schema: 'public', table },
          () => scheduleRefresh(table)
        );
      }
      channel = next;
      channel.subscribe((status) => {
        if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
          const now = Date.now();
          if (now - lastRealtimeWarningAt >= 5 * 60 * 1000) {
            lastRealtimeWarningAt = now;
            console.warn('CRM Realtime indisponible temporairement.');
          }
        }
      });
    };

    const handleOnline = () => {
      unsubscribe();
      clearOnlineReadCache();
      subscribe();
      // Les caches sont invalidés sans lancer de requêtes ; la page recharge
      // ses données à sa prochaine ouverture ou à la demande.
    };
    const handleOffline = unsubscribe;

    subscribe();
    window.addEventListener('online', handleOnline);
    window.addEventListener('offline', handleOffline);

    return () => {
      unsubscribe();
      if (refreshTimer) clearTimeout(refreshTimer);
      window.removeEventListener('online', handleOnline);
      window.removeEventListener('offline', handleOffline);
    };
  }, [enabled]);
};
