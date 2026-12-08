export function authFailure(status?: number) {
  if (status === 429) {
    return { status: 429, error: 'Trop de tentatives. Réessayez plus tard.' };
  }
  if (!status || status >= 500) {
    return { status: 503, error: 'Connexion temporairement indisponible. Réessayez dans quelques instants.' };
  }
  return { status: 401, error: 'Identifiant ou mot de passe incorrect.' };
}