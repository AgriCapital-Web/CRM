import { useRef, useState } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { useAuth } from "@/hooks/useAuth";
import { Eye, EyeOff, LogIn, UserPlus } from "lucide-react";
import AccountRequest from "@/pages/AccountRequest";
import { Dialog, DialogContent } from "@/components/ui/dialog";
import { toast } from "sonner";
import logoAgriCapital from "@/assets/logo-agricapital-v2.png";
import { APP_BUILD_VERSION } from "@/lib/appVersion";

const Login = ({ initialAccountRequestOpen = false }: { initialAccountRequestOpen?: boolean }) => {
  const [accountRequestOpen, setAccountRequestOpen] = useState(initialAccountRequestOpen);
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const [showPassword, setShowPassword] = useState(false);
  const [loginError, setLoginError] = useState<string | null>(null);
  const passwordInputRef = useRef<HTMLInputElement>(null);
  const { signIn } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!username.trim() || !password) {
      toast.error("Veuillez renseigner identifiant et mot de passe");
      return;
    }
    setIsLoading(true);
    setLoginError(null);
    try {
      const { error } = await signIn(username.trim(), password);
      if (error) {
        setLoginError(error.message || 'Connexion impossible. Réessayez dans quelques instants.');
        return;
      }
      // La session Supabase est déjà établie par signIn. Ne pas relancer ici
      // des lectures réseau successives : ProtectedRoute gère les droits et
      // l'éventuel changement obligatoire du mot de passe après hydratation.
      const requestedPath = (location.state as any)?.from?.pathname;
      const nextPath = typeof requestedPath === "string" && requestedPath.startsWith("/") ? requestedPath : "/dashboard";
      navigate(nextPath, { replace: true });
    } catch {
      setLoginError('Connexion temporairement indisponible. Réessayez dans quelques instants.');
    } finally {
      setIsLoading(false);
    }
  };

  return (
    <div className="login-page flex min-h-[100dvh] w-full min-w-0 flex-col overflow-x-clip lg:grid lg:grid-cols-[minmax(0,0.8fr)_minmax(0,1.2fr)]">
      {/* Panneau gauche - Branding (caché sur mobile, visible sur desktop) */}
      <div className="login-brand-panel relative hidden min-h-[100dvh] min-w-0 flex-col items-center justify-between overflow-hidden bg-primary px-[clamp(1rem,2.5vw,3rem)] pt-[clamp(1.5rem,5vh,3rem)] pb-[clamp(1.25rem,3vh,2rem)] text-white lg:flex">
        {/* Pattern décoratif */}
        <div className="absolute inset-0 opacity-10">
          <div className="absolute top-20 left-20 w-40 h-40 rounded-full border-2 border-white/30" />
          <div className="absolute bottom-32 right-16 w-64 h-64 rounded-full border-2 border-white/20" />
          <div className="absolute top-1/2 left-1/3 w-20 h-20 rounded-full bg-white/5" />
        </div>
        
        <div className="relative z-10 flex w-full min-w-0 max-w-full flex-1 flex-col items-center justify-center px-2 text-center">
          <img
            src={logoAgriCapital}
            alt="Logo officiel AgriCapital 360"
            
            className="mx-auto mb-[clamp(1rem,3vh,2rem)] block h-auto w-[min(88vw,34rem)] max-w-full max-h-[55svh] rounded-lg bg-white p-2 object-contain shadow-2xl"
          />
        </div>
        <p className="relative z-10 mt-auto mb-0 w-full shrink-0 pb-0 text-center text-xs font-normal italic text-white/80">
          Investir la terre. Cultiver l'avenir. – V {APP_BUILD_VERSION}
        </p>
      </div>


      {/* Panneau droit - Formulaire de connexion */}
      <div className="login-form-panel relative flex min-h-[100dvh] min-w-0 w-full flex-col items-center justify-between bg-gradient-to-b from-background via-background to-primary/5 px-[clamp(1rem,3vw,3.5rem)] pt-[clamp(1.25rem,4vh,3rem)] pb-0 lg:min-h-[100dvh] lg:justify-center">
{/* Logo mobile — sans cadre */}

        <div className="login-brand-mobile lg:hidden mb-5 w-full min-w-0 flex flex-col items-center px-1 py-2">
          <img
            src={logoAgriCapital}
            alt="Logo officiel AgriCapital 360"
            className="login-brand-mobile__logo mx-auto block h-auto max-w-[min(72vw,20rem)] object-contain"
          />
          
        </div>

        <div className="login-form-card mx-auto flex w-full min-w-0 max-w-[min(100%,52rem)] flex-col rounded-2xl border bg-card/95 p-[clamp(1rem,2.2vw,2.5rem)] shadow-lg lg:max-w-[42rem] lg:border-0 lg:bg-transparent lg:shadow-none">
          <div className="login-form-title mb-4 text-center lg:mb-8">
            <h2 className="text-[clamp(1.9rem,3vw,3rem)] font-bold leading-tight text-foreground">Connexion</h2>
            
          </div>

          <form onSubmit={handleLogin} className="space-y-3 sm:space-y-4">
            <div className="space-y-2">
              <Label htmlFor="username" className="text-foreground text-lg lg:text-xl font-semibold">
                Identifiant ou adresse e-mail
              </Label>
              <Input
                id="username"
                type="text"
                uppercase={false}
                placeholder="Identifiant, e-mail professionnel ou secondaire"
                value={username}
                onChange={(e) => { setUsername(e.target.value); setLoginError(null); }}
                aria-describedby={loginError ? 'login-error' : undefined}
                required
                className="login-input h-[clamp(3rem,6.5vh,4.25rem)] min-w-0 text-base sm:text-lg lg:text-[clamp(1rem,1.2vw,1.25rem)]"
                disabled={isLoading}
                autoComplete="username"
                autoCapitalize="none"
                autoCorrect="off"
                spellCheck={false}
                inputMode="text"
                onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); passwordInputRef.current?.focus(); } }}
              />
            </div>

            <div className="space-y-2">
              <div className="flex items-center justify-between">
                <Label htmlFor="password" className="text-foreground text-lg font-semibold">
                  Mot de passe
                </Label>
                <button
                  type="button"
                  tabIndex={-1}
                  onClick={() => navigate('/forgot-password')}
                  className="text-sm text-primary hover:underline font-semibold"
                >
                  Mot de passe oublié ?
                </button>
              </div>
              <div className="relative">
                <Input
                  id="password"
                  ref={passwordInputRef}
                  type={showPassword ? "text" : "password"}
                  uppercase={false}
                  placeholder="••••••••"
                  value={password}
                  onChange={(e) => { setPassword(e.target.value); setLoginError(null); }}
                  autoComplete="current-password"
                  aria-describedby={loginError ? 'login-error' : undefined}
                  required
                  className="login-input h-[clamp(3rem,6.5vh,4.25rem)] min-w-0 pr-12 sm:pr-14 text-base sm:text-lg lg:text-[clamp(1rem,1.2vw,1.25rem)]"
                  disabled={isLoading}
                />
                <Button
                  type="button"
                  variant="ghost"
                  size="icon"
                  className="absolute right-0 top-0 h-full w-12 sm:w-14 hover:bg-transparent"
                  onClick={() => setShowPassword(!showPassword)}
                >
                  {showPassword ? (
                    <EyeOff className="h-4 w-4 text-muted-foreground" />
                  ) : (
                    <Eye className="h-4 w-4 text-muted-foreground" />
                  )}
                </Button>
              </div>
            </div>

            {loginError && (
              <p id="login-error" role="alert" className="text-sm font-medium text-foreground">
                {loginError}
              </p>
            )}

            <Button
              type="submit"
              className="login-submit h-[clamp(3rem,6.5vh,4.25rem)] w-full whitespace-normal text-base font-semibold gap-2 sm:text-xl lg:text-[clamp(1rem,1.25vw,1.375rem)]"
              disabled={isLoading}
            >
              <LogIn className="h-4 w-4" />
              {isLoading ? "Connexion en cours..." : "Se connecter"}
            </Button>
          </form>

          <div className="login-account-request mt-6 text-center">
            <Button
              type="button"
              variant="link"
              onClick={() => setAccountRequestOpen(true)}
              className="max-w-full whitespace-normal text-center text-primary text-base lg:text-lg gap-2"
            >
              <UserPlus className="h-3.5 w-3.5" />
              Demander un compte
            </Button>
          </div>
</div>
        <p className="mt-auto mb-0 w-full shrink-0 pt-3 pb-0 text-center text-xs font-normal italic text-muted-foreground lg:hidden">
          Investir la terre. Cultiver l'avenir. – V {APP_BUILD_VERSION}
        </p>
        <div className="login-support mt-1 w-full shrink-0 border-t pt-2 pb-[max(env(safe-area-inset-bottom),0.35rem)] text-center lg:absolute lg:bottom-0 lg:left-0 lg:right-0 lg:mt-0 lg:px-[clamp(1rem,3vw,3.5rem)] lg:pt-4 lg:pb-[clamp(1rem,3vh,2rem)]">
          <p className="text-sm text-muted-foreground">
            Support: <a href="tel:+2250759566087" className="text-primary hover:underline font-medium">+225 07 59 56 60 87</a>
          </p>
        </div>
      </div>
      <Dialog open={accountRequestOpen} onOpenChange={setAccountRequestOpen}>
        <DialogContent className="account-request-dialog !w-[min(94vw,42rem)] !max-w-[42rem] !max-h-[88dvh] !overflow-y-auto !overflow-x-hidden !p-0 overscroll-contain sm:rounded-2xl">
          <AccountRequest embedded onClose={() => setAccountRequestOpen(false)} />
        </DialogContent>
      </Dialog>
</div>
  );
};

export default Login;
