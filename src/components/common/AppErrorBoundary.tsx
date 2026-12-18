import React from "react";

type Props = { children: React.ReactNode };
type State = { hasError: boolean; message?: string };

const RECOVERY_BUILD = "3.1.11";
let runtimeRecoveryAttempted = false;
const isStaleModuleError = (error: unknown) => /failed to fetch dynamically imported module|importing a module script failed|loading chunk .* failed|chunkloaderror|unable to preload css|cannot read properties of undefined.*default/i.test(error instanceof Error ? error.message : String(error || ""));

export class AppErrorBoundary extends React.Component<Props, State> {
  state: State = { hasError: false };

  static getDerivedStateFromError(error: unknown): State {
    return {
      hasError: true,
      message: error instanceof Error ? error.message : String(error || "Une erreur inattendue est survenue."),
    };
  }

  componentDidCatch(error: unknown, info: React.ErrorInfo) {
    console.error("[AgriCapital] Runtime render error", error, info);
    if (!isStaleModuleError(error) || runtimeRecoveryAttempted) return;
    runtimeRecoveryAttempted = true;
    try {
      const key = `agricapital:runtime-recovery:${RECOVERY_BUILD}`;
      if (window.sessionStorage.getItem(key) === "1") return;
      window.sessionStorage.setItem(key, "1");
    } catch { /* La récupération reste limitée à une tentative par chargement. */ }
    window.location.reload();
  }

  handleRetry = () => {
    this.setState({ hasError: false, message: undefined });
  };

  render() {
    if (!this.state.hasError) return this.props.children;
    return (
      <div className="min-h-screen flex items-center justify-center bg-background px-6">
        <div className="w-full max-w-lg rounded-2xl border bg-card p-6 text-center shadow-lg">
          <div className="mx-auto mb-4 flex h-12 w-12 items-center justify-center rounded-full bg-destructive/10 text-destructive text-xl font-bold">!</div>
          <h1 className="text-xl font-bold text-foreground">AgriCapital a rencontré un problème</h1>
          <p className="mt-2 text-sm text-muted-foreground">
            La page n'a pas pu être affichée correctement. Réessayez l’affichage. Vos données restent conservées ; aucune actualisation complète ne sera lancée.
          </p>
          <div className="mt-5 flex flex-wrap items-center justify-center gap-2">
            <button
              type="button"
              onClick={this.handleRetry}
              className="rounded-xl border px-5 py-2.5 text-sm font-semibold"
            >
              Réessayer
            </button>
            <button
              type="button"
              onClick={() => window.location.reload()}
              className="rounded-xl bg-primary px-5 py-2.5 text-sm font-semibold text-primary-foreground"
            >
              Recharger l’application
            </button>
          </div>
          {this.state.message && (
            <div className="mt-4 text-left"><p className="text-xs font-semibold text-destructive">Diagnostic technique</p><pre role="alert" className="mt-1 max-h-48 overflow-auto whitespace-pre-wrap break-words rounded-lg bg-muted p-3 text-xs">{this.state.message}</pre><button type="button" onClick={() => { void navigator.clipboard?.writeText(this.state.message || ""); }} className="mt-2 rounded border px-3 py-1 text-xs">Copier le diagnostic</button></div>
          )}
        </div>
      </div>
    );
  }
}
