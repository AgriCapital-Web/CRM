import { createContext, useContext, useEffect, useState, useCallback, useRef } from 'react';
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
  // Shared between the auth listener and signIn to close the redirect race.
  const loadedUserIdRef = useRef<string | null>(null);
  const signInInProgressRef = useRef(false);
  const { toast } = useToast();
  useGlobalRealtime(Boolean(user?.id));

  const loadProfileAndRoles = useCallback(async (userId: string): Promise<boolean> => {
    const cachedPromise = withTimeout(getCachedAuth(), 2500, "Cache local indisponible").catch(() => null);
    const profilePromise = withTimeout<any>(
      (supabase as any).from("profiles").select("*").eq("user_id", userId).maybeSingle(),
      6000, "Le chargement du profil prend trop de temps."
    ).then((result) => result.data || null).catch(() => null);
    const rolesPromise = withTimeout<any>(
      (supabase as any).from("user_roles").select("role").eq("user_id", userId).limit(1),
      6000, "Le chargement des autorisations prend trop de temps."
    ).then((result) => (result.data || []).map((row: any) => row.role).filter(Boolean).slice(0, 1)).catch(() => []);
    const clientPortalPromise = withTimeout<any>((supabase as any).rpc("crm_user_is_client_portal_user"), 6000, "La vérification de l’accès client prend trop de temps.").then((result) => result.data === true).catch(() => false);
    const requestApprovalPromise = withTimeout<any>((supabase as any).rpc("crm_user_account_request_approved"), 6000, "La vérification de l’approbation du compte prend trop de temps.").then((result) => result.data === true).catch(() => false);
    const [cached, primaryProfile, fetchedRoles, isClientPortal, requestApproved] = await Promise.all([cachedPromise, profilePromise, rolesPromise, clientPortalPromise, requestApprovalPromise]);
    let profileData = primaryProfile;
    let roles = fetchedRoles;
    if (!profileData) {
      profileData = await withTimeout<any>(
        (supabase as any).from("profiles").select("*").eq("id", userId).maybeSingle(),
        2500, "Le profil secondaire prend trop de temps."
      ).then((result) => result.data || null).catch(() => null);
    }
    // Le cache ne remplace jamais une vérification serveur lorsque le réseau est disponible.
    if (!navigator.onLine && !profileData && cached?.profile?.user_id === userId) profileData = cached.profile;
    if (!navigator.onLine && !roles.length && cached?.profile?.user_id === userId) roles = (cached.roles || []).slice(0, 1);
    const clientPortalAuthorized = isClientPortal && (!profileData || profileData.actif === true);
    const authorized = requestApproved && (clientPortalAuthorized || (profileData?.actif === true && roles.length > 0));
    setProfile(authorized ? (profileData || { user_id: userId, actif: true, client_portal: true }) : null);
    setUserRoles(authorized ? roles : []);
    return authorized;
  }, []);

  useEffect(() => {
    let disposed = false;
    const hydrateUser = async (userId: string, showLoading: boolean, force = false) => {
      if (loadedUserIdRef.current === userId && !force) return;
      loadedUserIdRef.current = userId;
      if (showLoading && !disposed) setLoading(true);
      try {
        const authorized = await loadProfileAndRoles(userId);
        if (!authorized) {
          try { await supabase.auth.signOut(); } catch { /* session refusée même si le réseau est instable */ }
        }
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
        // Même utilisateur : on garde la même référence pour ne pas relancer les effets des pages.
        setUser((previous) => (previous && nextSession?.user && previous.id === nextSession.user.id ? previous : (nextSession?.user ?? null)));

        if (event === 'SIGNED_OUT') clearOnlineReadCache();
        if (event === 'TOKEN_REFRESHED') return;

        // SIGNED_IN is emitted while signIn() is still performing the mandatory
        // server-side approval/profile checks. Do not start a parallel hydration
        // here: signIn() publishes the verified profile and roles before returning.
        if (event === 'SIGNED_IN' && nextSession?.user && signInInProgressRef.current) {
          const sameUser = loadedUserIdRef.current === nextSession.user.id;
          if (!sameUser) {
            loadedUserIdRef.current = nextSession.user.id;
            setLoading(true);
            setProfile(null);
            setUserRoles([]);
          }
          return;
        }

        if (nextSession?.user) {
          // Au retour sur l'onglet ou l'application, Supabase renvoie SIGNED_IN pour la même
          // session : aucun écran de chargement, aucun rechargement du profil dans ce cas.
          const sameUser = loadedUserIdRef.current === nextSession.user.id;
          const shouldHydrate = !sameUser || event === 'USER_UPDATED';
          if (shouldHydrate) {
            // Close the race between publishing the authenticated user and
            // starting profile/role hydration. ProtectedRoute must never see
            // user != null with loading === false and an empty profile/roles
            // snapshot, otherwise it can redirect a valid login back to /login.
            if (!sameUser) {
              setLoading(true);
              setProfile(null);
              setUserRoles([]);
            }
            // Defer Supabase queries until after the auth callback returns.
            window.setTimeout(() => {
              if (!disposed) void hydrateUser(
                nextSession.user.id,
                !sameUser,
                event === 'USER_UPDATED'
              );
            }, 0);
          }
        } else {
          loadedUserIdRef.current = null;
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
        loadedUserIdRef.current = null;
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
        await hydrateUser(currentSession.user.id, loadedUserIdRef.current !== currentSession.user.id);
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
    const authorized = await loadProfileAndRoles(user.id);
    if (!authorized) { try { await supabase.auth.signOut(); } catch { /* best effort */ } }
  }, [user?.id, loadProfileAndRoles]);

  const signIn = async (usernameOrEmail: string, password: string) => {
    signInInProgressRef.current = true;
    try {
    // Authentification hors ligne : comparaison PBKDF2 avec le sel unique mis en cache.
    const tryOfflineAuth = async (identifier?: string) => {
      const cached = await getCachedAuth();
      if (!cached || !cached.salt || cached.profile?.actif !== true || !Array.isArray(cached.roles) || cached.roles.length === 0) return false;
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

      // Résoudre d'abord tout identifiant, y compris les e-mails principal et
      // secondaire, vers l'adresse canonique du compte Auth. Si le service de
      // résolution est momentanément indisponible, une adresse e-mail reste
      // essayée directement : l'indisponibilité du RPC ne bloque pas Auth.
      const isEmailAddress = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
      const resolution = await resolveLogin(usernameOrEmail, password, (body, signal) =>
        supabase.functions.invoke('resolve-username', { body, signal })
      );
      if (!resolution.error && resolution.email) {
        email = resolution.email;
      } else if (!isEmailAddress) {
        return { error: resolution.error || { message: "Identifiant ou mot de passe incorrect." } };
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

      const userId = authData.user?.id;
      if (!userId) {
        await supabase.auth.signOut();
        return { error: { message: "Compte non reconnu. Aucun accès n’a été activé." } };
      }
      // Les vérifications post-authentification doivent toujours se terminer :
      // sans délai maximal, le formulaire reste bloqué sur « Connexion en cours… »
      // même si Supabase Auth a déjà accepté les identifiants.
      const [profileRead, rolesRead] = await Promise.all([
        withTimeout<any>(
          (supabase as any).from("profiles").select("*").eq("user_id", userId).maybeSingle(),
          8000,
          "La vérification du profil prend trop de temps."
        ).catch((error) => ({ data: null, error })),
        withTimeout<any>(
          (supabase as any).from("user_roles").select("role").eq("user_id", userId).limit(1),
          8000,
          "La vérification des autorisations prend trop de temps."
        ).catch((error) => ({ data: null, error })),
      ]);
      let activeProfile = profileRead.data;
      let activeProfileError = profileRead.error;
      const activeRoles = rolesRead.data;
      const activeRolesError = rolesRead.error;
      if (!activeProfile && !activeProfileError) {
        const fallback = await withTimeout<any>(
          (supabase as any).from("profiles").select("*").eq("id", userId).maybeSingle(),
          4000,
          "La vérification secondaire du profil prend trop de temps."
        ).catch((error) => ({ data: null, error }));
        activeProfile = fallback.data;
        activeProfileError = fallback.error;
      }
      if (activeProfileError || activeRolesError) {
        await supabase.auth.signOut();
        return { error: { message: "La connexion a été acceptée, mais la vérification du profil ou des autorisations n’a pas abouti. Réessayez dans quelques instants." } };
      }
      const requestApprovalCheck = await withTimeout<any>((supabase as any).rpc("crm_user_account_request_approved"), 8000, "La vérification de l’approbation prend trop de temps.");
      if (requestApprovalCheck.error || requestApprovalCheck.data !== true) {
        await supabase.auth.signOut();
        return { error: { message: "Votre demande de compte n’a pas encore été approuvée. L’accès à AgriCapital 360 reste bloqué jusqu’à validation par l’administrateur." } };
      }
      const portalCheck = await withTimeout<any>((supabase as any).rpc("crm_user_is_client_portal_user"), 8000, "La vérification du type de compte prend trop de temps.");
      const clientPortalAuthorized = portalCheck.data === true && (!activeProfile || activeProfile.actif === true);
      if (!clientPortalAuthorized && (activeProfile?.actif !== true || !(activeRoles || []).some((row: any) => Boolean(row.role)))) {
        await supabase.auth.signOut();
        return { error: { message: "Ce compte n’est pas encore validé et activé par une personne autorisée." } };
      }

 
      // Publier immédiatement l'état authentifié et son profil validé AVANT
      // de retourner à Login : sinon ProtectedRoute peut lire user=null/loading=false
      // pendant le court délai du listener Supabase et rediriger vers /login.
      const resolvedRoles = (activeRoles || [])
        .map((row: any) => row.role)
        .filter((role: unknown): role is string => typeof role === "string" && Boolean(role))
        .slice(0, 1);
      const resolvedProfile = activeProfile || (clientPortalAuthorized
        ? { user_id: userId, actif: true, client_portal: true }
        : null);
      if (!resolvedProfile || (!clientPortalAuthorized && resolvedRoles.length === 0)) {
        await supabase.auth.signOut();
        return { error: { message: "Le profil autorisé n’a pas pu être chargé. Réessayez dans quelques instants." } };
      }
      loadedUserIdRef.current = userId;
      setSession(authData.session ?? null);
      setUser(authData.user);
      setProfile(resolvedProfile);
      setUserRoles(resolvedRoles);
      setLoading(false);

      // Le cache hors ligne est préparé en arrière-plan : il ne doit jamais retarder
      // la connexion ni maintenir le formulaire bloqué après une authentification réussie.
      if (activeProfile && (activeRoles || []).length > 0) void (async () => {
        const salt = generateAuthSalt();
        const hashed = await hashPassword(password, salt);
        await cacheAuthCredentials(email, hashed, salt, activeProfile, (activeRoles || []).map((r: any) => r.role).filter(Boolean).slice(0, 1));
      })().catch((cacheErr) => console.warn("Failed to cache auth:", cacheErr));

      toast({ title: "Connexion réussie", description: "Bienvenue sur AgriCapital 360" });
      return { error: null };
    } catch (error: any) {
      console.error('Sign in error:', error);
      // Ne jamais laisser une session partiellement authentifiée derrière l'écran
      // de connexion si une vérification serveur a échoué ou expiré.
      try { await supabase.auth.signOut(); } catch { /* best effort */ }
      loadedUserIdRef.current = null;
      setSession(null);
      setUser(null);
      setProfile(null);
      setUserRoles([]);
      setLoading(false);
      // Last resort: try offline auth
      try {
        if (await tryOfflineAuth(usernameOrEmail)) {
          toast({ title: "Connexion hors ligne", description: "Erreur réseau — mode hors ligne activé." });
          return { error: null };
        }
      } catch { /* best effort */ }
      return { error: { message: getSafeErrorMessage(error, 'Connexion temporairement indisponible. Réessayez dans quelques instants.') } };
    }
    } finally {
      signInInProgressRef.current = false;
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
