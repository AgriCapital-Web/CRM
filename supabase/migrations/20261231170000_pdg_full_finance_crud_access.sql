-- PDG: accès complet aux opérations financières et comptables.
-- Les journaux d'audit restent immuables : consultation uniquement.
-- Les politiques sont additives et ne modifient pas les périmètres des autres rôles.

DO $$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'finance_expense_requests',
    'finance_expense_request_approvals',
    'finance_personal_budget_allocations',
    'finance_personal_budget_transfers'
  ]
  LOOP
    IF to_regclass(format('public.%I', v_table)) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', v_table);
      EXECUTE format('DROP POLICY IF EXISTS pdg_full_finance_access ON public.%I', v_table);
      EXECUTE format(
        'CREATE POLICY pdg_full_finance_access ON public.%I FOR ALL TO authenticated USING (private.finance_is_pdg()) WITH CHECK (private.finance_is_pdg())',
        v_table
      );
      EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.%I TO authenticated', v_table);
    END IF;
  END LOOP;
END $$;

-- Visibilité PDG sur les journaux de contrôle, sans possibilité de réécrire
-- ou d'effacer les traces qui garantissent l'intégrité comptable.
DO $$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'finance_payout_audit_events',
    'strategic_plan_audit'
  ]
  LOOP
    IF to_regclass(format('public.%I', v_table)) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', v_table);
      EXECUTE format('DROP POLICY IF EXISTS pdg_read_finance_audit ON public.%I', v_table);
      EXECUTE format(
        'CREATE POLICY pdg_read_finance_audit ON public.%I FOR SELECT TO authenticated USING (private.finance_is_pdg())',
        v_table
      );
      EXECUTE format('GRANT SELECT ON TABLE public.%I TO authenticated', v_table);
    END IF;
  END LOOP;
END $$;

-- Vérification explicite de l'identité PDG : aucun accès anonyme ou simple
-- utilisateur globalement connecté ne peut bénéficier de ces politiques.
COMMENT ON POLICY pdg_full_finance_access ON public.finance_expense_requests
  IS 'Accès CRUD réservé au rôle PDG; RLS reste la barrière serveur.';
