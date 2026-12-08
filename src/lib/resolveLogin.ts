type LoginError = {
  code: 'invalid_credentials' | 'rate_limited' | 'unavailable';
  message: string;
};

type InvokeResult = { data: unknown; error: unknown };
type LoginInvoker = (body: { username: string; password: string; mode: 'login' }, signal: AbortSignal) => Promise<InvokeResult>;

export function loginFailure(status?: number): LoginError {
  if (status === 400 || status === 401) {
    return { code: 'invalid_credentials', message: 'Identifiant ou mot de passe incorrect.' };
  }
  if (status === 429) {
    return { code: 'rate_limited', message: 'Trop de tentatives. Réessayez plus tard.' };
  }
  return { code: 'unavailable', message: 'Connexion temporairement indisponible. Réessayez dans quelques instants.' };
}

/** A rejected login is a form result, not an unhandled application error. */
export async function resolveLogin(identifier: string, password: string, invoke: LoginInvoker) {
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    const timeout = new Promise<never>((_, reject) => {
      timer = setTimeout(() => {
        controller.abort();
        reject(new Error('Login timeout'));
      }, 15_000);
    });
    const { data, error } = await Promise.race([
      invoke({ username: identifier.trim(), password, mode: 'login' }, controller.signal),
      timeout,
    ]);
    if (error) {
      const context = typeof error === 'object' && error !== null && 'context' in error ? error.context : null;
      const status = context instanceof Response ? context.status : undefined;
      return { email: null, error: loginFailure(status) };
    }
    const email = typeof data === 'object' && data !== null && 'email' in data ? data.email : null;
    if (typeof email !== 'string' || !email.trim()) {
      return { email: null, error: loginFailure() };
    }
    return { email: email.trim().toLowerCase(), error: null };
  } catch {
    return { email: null, error: loginFailure() };
  } finally {
    clearTimeout(timer);
  }
}