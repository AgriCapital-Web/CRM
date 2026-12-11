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

    const pendingTables = new Set<string>();
    const scheduleRefresh = (table: string) => {
      pendingTables.add(table);
      if (refreshTimer) clearTimeout(refreshTimer);
      refreshTimer = setTimeout(() => {
        refreshTimer = undefined;
        const changedTables = new Set(pendingTables);
        pendingTables.clear();
        // Une modification métier ne doit pas relancer toutes les pages ouvertes.
        // Seules les requêtes qui déclarent leurs dépendances sont invalidées.
        void qc.invalidateQueries({
          refetchType: 'active',
          predicate: (query) => {
            const dependencies = query.meta?.realtimeTables;
            return Array.isArray(dependencies) && dependencies.some(
              (table) => typeof table === 'string' && changedTables.has(table)
            );
          },
        });
      }, 600);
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
          console.warn('CRM Realtime:', status);
        }
      });
    };

    const handleOnline = () => {
      unsubscribe();
      subscribe();
      // Chaque page active gère son propre rafraîchissement à la reconnexion.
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
