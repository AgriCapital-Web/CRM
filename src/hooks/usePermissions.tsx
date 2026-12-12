import { useCallback, useMemo } from "react";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { cachePermissionMatrix, getCachedPermissionMatrix } from "@/lib/offlineDb";

type PermissionMatrix = Record<string, string[]>;
type PermissionMatrixResult = {
  matrix: PermissionMatrix;
  fromDatabase: boolean;
};

const effectivePermissionsKey = (userId: string) => `__effective_permissions__:${userId}`;

function withTimeout<T>(promise: PromiseLike<T>, ms: number): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error("Le chargement des autorisations a expiré.")), ms);
    Promise.resolve(promise).then((value) => resolve(value), (error) => reject(error)).finally(() => clearTimeout(timer));
  });
}/**
 * The database returns the effective permission set for the signed-in user.
 * The client does not combine role names, hard-coded exceptions, or a local
 * role-to-permission matrix to decide which actions are available.
 */
async function fetchEffectivePermissions(userId: string): Promise<PermissionMatrixResult> {
  try {
    const { data, error } = await withTimeout<any>(
      (supabase as any).rpc("crm_current_user_permissions"),
      20000
    );
    if (error) throw error;

    const permissions = Array.isArray(data)
      ? data.filter((value): value is string => typeof value === "string")
      : [];

    const matrix = { [effectivePermissionsKey(userId)]: permissions };
    try {
      await cachePermissionMatrix(matrix);
    } catch {
      // The database response remains authoritative even if offline caching fails.
    }
    return { matrix, fromDatabase: true };
  } catch (error) {
    // Never reuse an old role matrix while the device is online: a changed role
    // could otherwise keep a stale client-only capability after promotion.
    if (typeof navigator !== "undefined" && navigator.onLine) throw error;
    // Offline mode may use only the last effective set returned by the database.
    // The previous role matrix is deliberately not reconstructed in the browser.
    try {
      const cached = await getCachedPermissionMatrix();
      return {
        matrix: {
          [effectivePermissionsKey(userId)]: cached?.[effectivePermissionsKey(userId)] || [],
        },
        fromDatabase: false,
      };
    } catch {
      return { matrix: { [effectivePermissionsKey(userId)]: [] }, fromDatabase: false };
    }
  }
}

function useEffectivePermissionSnapshot() {
  const { user } = useAuth();
  const query = useQuery({
    queryKey: ["effective-permissions", user?.id || "anonymous"],
    queryFn: () => {
      if (!user?.id) throw new Error("Session requise.");
      return fetchEffectivePermissions(user.id);
    },
    enabled: Boolean(user?.id),
    // Supabase Free peut redémarrer temporairement son instance. Garder
    // la vérification serveur et réessayer assez longtemps pour attendre son retour,
    // sans remplacer les autorisations par une matrice locale.
    retry: (failureCount, error: any) => {
      const status = Number(error?.status || error?.context?.status || 0);
      if ([400, 401, 403, 404].includes(status)) return false;
      return failureCount < 8;
    },
    retryDelay: attempt => Math.min(1000 * 2 ** attempt, 15000),
    staleTime: 10 * 60 * 1000,
    gcTime: 30 * 60 * 1000,
    // Les autorisations ne changent pas à chaque focus de fenêtre. Éviter de
    // relancer le RPC à chaque retour sur l’onglet réduit les pointes de charge.
    // Le bouton Réessayer et les invalidations explicites restent disponibles.
    refetchOnMount: true,
    refetchOnWindowFocus: false,
    refetchOnReconnect: true,
  });

  return {
    matrix: query.data?.matrix || {},
    loading: Boolean(user?.id) && query.isPending,
    error: query.error,
    // A failed background refresh must not unmount an already verified page.
    // Only this user's in-memory server response is reused; RLS remains authoritative.
    isError: query.isError && !query.data,
    fromDatabase: query.data?.fromDatabase || false,
    reload: async () => {
      if (user?.id) await query.refetch();
    },
  };
}

/** Matrice rôle → permissions. Accessible uniquement aux profils autorisés par la RLS de role_permissions. */
export function useRolePermissionMatrix() {
  const { user } = useAuth();
  const query = useQuery({
    queryKey: ["role-permission-matrix", user?.id || "anonymous"],
    queryFn: async () => {
      const { data, error } = await (supabase as any)
        .from("role_permissions")
        .select("role_code,permission_code")
        .order("role_code")
        .order("permission_code");
      if (error) throw error;
      const matrix: PermissionMatrix = {};
      for (const row of data ?? []) {
        if (!row?.role_code || !row?.permission_code) continue;
        const permissions = matrix[row.role_code] ?? [];
        if (!permissions.includes(row.permission_code)) permissions.push(row.permission_code);
        matrix[row.role_code] = permissions;
      }
      return matrix;
    },
    enabled: Boolean(user?.id),
    staleTime: 10 * 60 * 1000,
    gcTime: 30 * 60 * 1000,
    refetchOnMount: true,
    refetchOnWindowFocus: false,
    refetchOnReconnect: false,
  });

  return {
    matrix: query.data ?? {},
    loading: Boolean(user?.id) && query.isPending,
    fromDatabase: query.isSuccess && !query.isError,
    reload: async () => {
      if (user?.id) await query.refetch();
    },
  };
}

/** Permissions effectives et capacités calculées côté base de données. */
export function usePermissions() {
  const { user, userRoles } = useAuth();
  const { matrix, loading, error, isError, fromDatabase, reload } = useEffectivePermissionSnapshot();
  // Le PDG et le DG ne doivent jamais basculer sur l'espace client,
  // même si une permission client_only résiduelle est renvoyée par la base.
  const isGlobalExecutive = userRoles.some((role) => ["pdg", "dg"].includes(String(role).trim().toLowerCase()));

  const permissions = useMemo(
    () => new Set<string>(matrix[user?.id ? effectivePermissionsKey(user.id) : ""] || []),
    [matrix, user?.id],
  );

  const can = useCallback(
    (permission: string) => isGlobalExecutive || permissions.has(permission),
    [permissions, isGlobalExecutive],
  );
  const canAny = useCallback(
    (...requested: string[]) => isGlobalExecutive || requested.some((permission) => permissions.has(permission)),
    [permissions, isGlobalExecutive],
  );
  const canAll = useCallback(
    (...requested: string[]) => isGlobalExecutive || requested.every((permission) => permissions.has(permission)),
    [permissions, isGlobalExecutive],
  );

  // These are capabilities returned by SQL, not role-name checks in React.
  const capabilities = useMemo(() => ({
    globalAdmin: isGlobalExecutive || permissions.has("system.global_admin"),
    canSuperviseLeads: permissions.has("system.can_supervise_leads"),
    serviceClient: permissions.has("system.service_client"),
    commercialAssignable: permissions.has("system.commercial_assignable"),
    commercialManager: permissions.has("system.commercial_manager"),
    commercialDirector: permissions.has("system.commercial_director"),
    technicalManager: permissions.has("system.technical_manager"),
    manageAccountRequests: permissions.has("system.manage_account_requests"),
    manageUserCredentials: permissions.has("system.manage_user_credentials"),
    clientOnly: !isGlobalExecutive && permissions.has("system.client_only") && (fromDatabase || (typeof navigator !== "undefined" && !navigator.onLine)),
    transferPlantation: permissions.has("system.transfer_plantation"),
    independentServiceCustomers: permissions.has("system.independent_service_customers"),
    independentServiceProformas: permissions.has("system.independent_service_proformas"),
    independentServiceItems: permissions.has("system.independent_service_items"),
    viewTeamCommissions: permissions.has("system.view_team_commissions"),
    commercialRole: permissions.has("system.commercial_role"),
    zoneScopeGlobal: permissions.has("system.zone_scope_global"),
    independentServiceWrite: permissions.has("system.independent_service_write"),
    independentServiceOperations: permissions.has("system.independent_service_operations"),
    manageHR: permissions.has("system.manage_hr"),
  }), [permissions, fromDatabase, isGlobalExecutive]);

  return {
    can,
    canAny,
    canAll,
    permissions,
    capabilities,
    loading,
    error,
    isError,
    fromDatabase,
    reload,
  };
}
