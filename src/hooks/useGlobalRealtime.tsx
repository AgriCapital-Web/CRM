import { useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';

/**
 * Un seul canal Supabase regroupe les changements métier.
 * Les abonnements séparés multipliaient les connexions Realtime et chaque
 * événement relançait toutes les requêtes actives du CRM.
 */
const TABLES = [
  'paiements', 'clients', 'plantations', 'commissions', 'portefeuilles',
  'notifications', 'documents_acquisition', 'parcelles', 'proprietaires_terres',
  'offres', 'promotions', 'leads', 'profiles', 'offre_formulaire_etapes',
  'offre_formulaire_documents', 'offre_formulaire_contrats', 'portail_messages',
  'client_enquetes', 'client_cotitulaires_mandataires', 'interventions_techniques',
  'rapports_visites_techniques', 'tickets_techniques', 'photos_plantation',
  'beneficiaire_attributions', 'beneficiaire_documents',
];

export const useGlobalRealtime = () => {
  const qc = useQueryClient();

  useEffect(() => {
    let channel: ReturnType<typeof supabase.channel> | null = null;
    let refreshTimer: ReturnType<typeof setTimeout> | undefined;

    const scheduleRefresh = () => {
      if (refreshTimer) clearTimeout(refreshTimer);
      refreshTimer = setTimeout(() => {
        refreshTimer = undefined;
        void qc.invalidateQueries({ refetchType: 'active' });
      }, 500);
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
          scheduleRefresh
        );
      }
      channel = next;
      channel.subscribe((status) => {
        if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
          console.warn('CRM Realtime:', status);
        }
      });
    };

    const handleOnline = () => {
      unsubscribe();
      subscribe();
      scheduleRefresh();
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
  }, [qc]);
};
