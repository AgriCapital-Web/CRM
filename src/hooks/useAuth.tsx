import { createContext, useContext, useEffect, useState, useCallback } from 'react';
import { supabase } from '@/integrations/supabase/client';
import { User, Session } from '@supabase/supabase-js';
import { useToast } from '@/hooks/use-toast';
import { cacheAuthCredentials, getCachedAuth, hashPassword, generateAuthSalt } from '@/lib/offlineDb';
import { getSafeErrorMessage } from '@/lib/safeError';
import { resolveLogin } from '@/lib/resolveLogin';
import { clearOnlineReadCache } from '@/lib/offlineHttp';
import { useGlobalRealtime } from '@/hooks/useGlobalRealtime';


interface AuthContextType {
  user: User | null;
  session: Session | null;
  profile: any | null;
  userRoles: string[];
  loading: boolean;
  signIn: (usernameOrEmail: string, password: string) => Promise<{ error: any }>;
  signOut: () => Promise<void>;
  refreshProfile: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

function withTimeout<T>(promise: PromiseLike<T>, ms: number, message: string): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(message)), ms);
    Promise.resolve(promise).then((value) => resolve(value), (error) => reject(error)).finally(() => clearTimeout(timer));
  });
}export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [session, setSession] = useState<Session | null>(null);
  const [profile, setProfile] = useState<any | null>(null);
  const [userRoles, setUserRoles] = useState<string[]>([]);
  const [loading, setLoading] = useState(true);
  const { toast } = useToast();
  useGlobalRealtime(Boolean(user?.id));

  const loadProfileAndRoles = useCallback(async (userId: string) => {
    // Le profil, les rôles et le cache sont chargés en parallèle : une requête
    // lente ne doit plus bloquer toute l'hydratation après une connexion valide.
    const cachedPromise = withTimeout(
      getCachedAuth(),
      2500,
      'Cache local indisponible'
    ).catch(() => null);

    const profilePromise = withTimeout<any>(
      (supabase as any)
        .from('profiles')
        .select('*')
        .eq('user_id', userId)
        .maybeSingle(),
      6000,
      'Le chargement du profil prend trop de temps.'
    ).then((result) => result.data || null).catch(() => null);

    const rolesPromise = withTimeout<any>(
      (supabase as any)
        .from('user_roles')
        .select('role')
        .eq('user_id', userId)
        .limit(1),
      6000,
      'Le chargement des autorisations prend trop de temps.'
    ).then((result) => (result.data || []).map((row: any) => row.role).filter(Boolean).slice(0, 1))
      .catch(() => []);

    const [cached, primaryProfile, fetchedRoles] = await Promise.all([
      cachedPromise,
      profilePromise,
      rolesPromise,
    ]);

    let profileData = primaryProfile;
    let roles = fetchedRoles;

    // Ancien schéma : certaines installations liaient encore profiles.id à auth.users.id.
    if (!profileData) {
      profileData = await withTimeout<any>(
        (supabase as any)
          .from('profiles')
          .select('*')
          .eq('id', userId)
          .maybeSingle(),
        2500,
        'Le profil secondaire prend trop de temps.'
      ).then((result) => result.data || null).catch(() => null);
    }

    // Le cache est réservé au même utilisateur et sert de secours lorsque
    // PostgreSQL/PostgREST est momentanément indisponible.
    if (!profileData && cached?.profile?.user_id === userId) profileData = cached.profile;
    if (!roles.length && cached?.profile?.user_id === userId) roles = (cached.roles || []).slice(0, 1);

    setProfile(profileData || null);
    setUserRoles(roles);
  }, []);

  useEffect(() => {
    let disposed = false;
    let loadedUserId: string | null = null;

    const hydrateUser = async (userId: string, showLoading: boolean, force = false) => {
      if (loadedUserId === userId && !force) return;
      loadedUserId = userId;
      if (showLoading && !disposed) setLoading(true);
      try {
        await loadProfileAndRoles(userId);
      } finally {
        if (!disposed) setLoading(false);
      }
    };

    // Keep the auth listener lightweight. A routine token refresh must not
    // re-fetch the profile, toggle route guards, or unmount the current page.
    const { data: { subscription } } = supabase.auth.onAuthStateChange(
      (event, nextSession) => {
        if (disposed) return;
        setSession(nextSession);
        setUser(nextSession?.user ?? null);

        if (event === 'SIGNED_OUT') clearOnlineReadCache();
        if (event === 'TOKEN_REFRESHED') return;

        if (nextSession?.user) {
          const shouldHydrate = event === 'INITIAL_SESSION' || event === 'SIGNED_IN' ||
            event === 'USER_UPDATED' || loadedUserId !== nextSession.user.id;
          if (shouldHydrate) {
            // Defer Supabase queries until after the auth callback returns.
            window.setTimeout(() => {
              if (!disposed) void hydrateUser(
                nextSession.user.id,
                loadedUserId !== nextSession.user.id,
                event === 'USER_UPDATED'
              );
            }, 0);
          }
        } else {
          loadedUserId = null;
          setProfile(null);
          setUserRoles([]);
          setLoading(false);
        }
      }
    );

    // Resolve the initial session as a fallback. The listener and this lookup
    // can race; hydrateUser's identity guard prevents duplicate profile loads.
    supabase.auth.getSession().then(async ({ data: { session: currentSession }, error }) => {
      if (disposed) return;
      if (error && /refresh.*token/i.test(error.message || '')) {
        try { await supabase.auth.signOut(); } catch { /* best effort */ }
        if (disposed) return;
        loadedUserId = null;
        setSession(null);
        setUser(null);
        setProfile(null);
        setUserRoles([]);
        setLoading(false);
        return;
      }
      setSession(currentSession);
      setUser(currentSession?.user ?? null);
      if (currentSession?.user) {
        await hydrateUser(currentSession.user.id, loadedUserId !== currentSession.user.id);
      } else {
        setLoading(false);
      }
    }).catch((error) => {
      console.error('Unable to restore auth session:', error);
      if (!disposed) setLoading(false);
    });

    return () => {
      disposed = true;
      subscription.unsubscribe();
    };
  }, [loadProfileAndRoles]);

  const refreshProfile = useCallback(async () => {
    if (!user?.id) return;
    await loadProfileAndRoles(user.id);
  }, [user?.id, loadProfileAndRoles]);

  const signIn = async (usernameOrEmail: string, password: string) => {
    // Authentification hors ligne : comparaison PBKDF2 avec le sel unique mis en cache.
    const tryOfflineAuth = async (identifier?: string) => {
      const cached = await getCachedAuth();
      if (!cached || !cached.salt) return false;
      if (identifier) {
        const normalizedIdentifier = identifier.trim().toLowerCase();
        const emailMatch = [cached.email, cached.profile?.email, cached.profile?.adresse_mail_secondaire]
          .some((value) => typeof value === 'string' && value.trim().toLowerCase() === normalizedIdentifier);
        const usernameMatch = cached.profile?.username?.toLowerCase() === normalizedIdentifier;
        if (!emailMatch && !usernameMatch) return false;
      }
      const hashed = await hashPassword(password, cached.salt);
      if (hashed !== cached.passwordHash) return false;
      try {
        if (cached.profile?.user_id) window.localStorage.setItem("agricapital_offline_user_id", cached.profile.user_id);
      } catch { /* Offline authentication must still work when localStorage is restricted. */ }
      setUser({ id: cached.profile?.user_id, email: cached.email } as any);
      setProfile({ ...cached.profile, offline_session: true });
      setUserRoles((cached.roles || []).slice(0, 1));
      setLoading(false);
      return true;
    };

    try {
      let email = usernameOrEmail.trim().toLowerCase();

      if (!navigator.onLine) {
        const cached = await getCachedAuth();
        if (!cached || !cached.salt) {
          return { error: { message: 'Aucune donnée hors ligne disponible. Connectez-vous en ligne d\'abord.' } };
        }
        if (await tryOfflineAuth(usernameOrEmail)) {
          toast({
            title: "Connexion hors ligne",
            description: "Mode hors ligne activé. Les données seront synchronisées dès le retour du réseau.",
          });
          return { error: null };
        }
        return { error: { message: 'Identifiants incorrects (mode hors ligne)' } };
      }

      // Un e-mail de connexion est envoyé directement à Supabase Auth.
      // L'Edge Function de résolution n'est nécessaire que pour les identifiants
      // courts ; son indisponibilité ne doit jamais bloquer une connexion par e-mail.
      const isEmailAddress = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
      if (!isEmailAddress) {
        const resolution = await resolveLogin(usernameOrEmail, password, (body, signal) =>
          supabase.functions.invoke('resolve-username', { body, signal })
        );
        if (resolution.error || !resolution.email) return { error: resolution.error };
        email = resolution.email;
      }

      let { data: authData, error } = await withTimeout(
        supabase.auth.signInWithPassword({ email, password }),
        15000,
        'Le serveur met trop de temps à répondre. Vérifiez votre connexion puis réessayez.'
      );

      // Un e-mail secondaire/professionnel peut être un alias du compte Auth.
      // Si l'adresse directe n'est pas reconnue, on tente alors la résolution serveur.
      if (error && isEmailAddress && /invalid login credentials/i.test(error.message || '')) {
        const resolution = await resolveLogin(usernameOrEmail, password, (body, signal) =>
          supabase.functions.invoke('resolve-username', { body, signal })
        );
        if (!resolution.error && resolution.email && resolution.email !== email) {
          email = resolution.email;
          const retry = await withTimeout(
            supabase.auth.signInWithPassword({ email, password }),
            15000,
            'Le serveur met trop de temps à répondre. Vérifiez votre connexion puis réessayez.'
          );
          authData = retry.data;
          error = retry.error;
        }
      }

      if (error) {
        // Fallback to offline auth if network error
        if (error.message?.includes('fetch') || error.message?.includes('network')) {
          if (await tryOfflineAuth(email)) {
            toast({ title: "Connexion hors ligne", description: "Réseau instable — mode hors ligne activé." });
            return { error: null };
          }
        }
        return { error: { message: /invalid login credentials/i.test(error.message || '')
          ? 'Identifiant ou mot de passe incorrect.'
          : getSafeErrorMessage(error, 'Connexion temporairement indisponible. Réessayez dans quelques instants.') } };
      }

      // Le cache hors ligne est préparé en arrière-plan : il ne doit jamais retarder
      // la connexion ni maintenir le formulaire bloqué après une authentification réussie.
      void (async () => {
        const userId = authData.user?.id;
        if (!userId) return;
        const { data: prof } = await withTimeout<any>(
          (supabase as any).from('profiles').select('*').eq('user_id', userId).maybeSingle(),
          8000,
          'Cache profil indisponible'
        );
        const { data: roles } = await withTimeout<any>(
          (supabase as any).from('user_roles').select('role').eq('user_id', userId).limit(1),
          8000,
          'Cache rôles indisponible'
        );
        const rolesList = (roles || []).map((r: any) => r.role).filter(Boolean).slice(0, 1);
        if (prof) {
          const salt = generateAuthSalt();
          const hashed = await hashPassword(password, salt);
          await cacheAuthCredentials(email, hashed, salt, prof, rolesList);
        }
      })().catch((cacheErr) => console.warn('Failed to cache auth:', cacheErr));

      toast({ title: "Connexion réussie", description: "Bienvenue sur AgriCapital 360" });
      return { error: null };
    } catch (error: any) {
      console.error('Sign in error:', error);
      // Last resort: try offline auth
      try {
        if (await tryOfflineAuth(usernameOrEmail)) {
          toast({ title: "Connexion hors ligne", description: "Erreur réseau — mode hors ligne activé." });
          return { error: null };
        }
      } catch { /* best effort */ }
      return { error: { message: getSafeErrorMessage(error, 'Connexion temporairement indisponible. Réessayez dans quelques instants.') } };
    }
  };


  const signOut = async () => {
    try { window.localStorage.removeItem("agricapital_offline_user_id"); } catch { /* best effort */ }
    const { error } = await supabase.auth.signOut();
    if (error) {
      toast({
        variant: "destructive",
        title: "Erreur",
        description: "Impossible de se déconnecter",
      });
    } else {
      clearOnlineReadCache();
      toast({
        title: "Déconnexion",
        description: "À bientôt !",
      });
    }
  };

  useEffect(() => {
    if (!user?.id) return;
    const channel = supabase
      .channel(`profile-sync-${user.id}`)
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'profiles', filter: `user_id=eq.${user.id}` }, (payload) => {
        setProfile(payload.new);
      })
      .subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, [user?.id]);

  return (
    <AuthContext.Provider value={{
      user,
      session,
      profile,
      userRoles,
      loading,
      signIn,
      signOut,
      refreshProfile
    }}>
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  const context = useContext(AuthContext);
  if (context === undefined) {
    throw new Error('useAuth must be used within an AuthProvider');
  }
  return context;
}
