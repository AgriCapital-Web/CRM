import { useCallback, useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Clock3, History, Info } from "lucide-react";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { formatDistanceToNow } from "date-fns";
import { fr } from "date-fns/locale";

type Activity = { id: string; occurred_at: string; actor_label: string; module_label: string; action_label: string; summary: string; detail?: Record<string, any> | null };

export function ActivityJournal() {
  const { profile } = useAuth();
  const [items, setItems] = useState<Activity[]>([]);
  const [selected, setSelected] = useState<Activity | null>(null);
  const load = useCallback(async () => {
    if (profile?.type_compte !== "interne") return;
    const { data, error } = await (supabase as any).rpc("activity_journal_recent", { p_limit: 5 });
    if (!error) setItems((data || []) as Activity[]);
  }, [profile?.type_compte]);
  useEffect(() => {
    void load();
    if (profile?.type_compte !== "interne") return;
    // La table reste volontairement inaccessible en lecture directe (RLS).
    // Le RPC autorisé fournit les cinq dernières actions sans exposer les détails sensibles.
    const interval = window.setInterval(() => { void load(); }, 15000);
    return () => { window.clearInterval(interval); };
  }, [load, profile?.type_compte]);
  if (profile?.type_compte !== "interne") return null;
  return <Card className="mt-5">
    <CardHeader className="pb-3"><CardTitle className="flex items-center gap-2 text-sm"><History className="h-4 w-4" />Activité récente</CardTitle></CardHeader>
    <CardContent className="space-y-3">
      {items.length === 0 ? <p className="text-sm text-muted-foreground">Aucune action récente à afficher.</p> : items.map(item =>
        <button key={item.id} type="button" onClick={() => setSelected(item)} className="flex w-full min-w-0 items-start justify-between gap-3 border-b pb-2 text-left last:border-0 last:pb-0 hover:bg-muted/40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
          <div className="min-w-0"><p className="truncate text-sm font-medium">{item.summary}</p><p className="text-xs text-muted-foreground">{item.actor_label} · {item.module_label}</p></div>
          <span className="flex shrink-0 items-center gap-1 whitespace-nowrap text-xs text-muted-foreground"><Clock3 className="h-3 w-3" />{formatDistanceToNow(new Date(item.occurred_at), { addSuffix: true, locale: fr })}<Info className="ml-1 h-3 w-3" /></span>
        </button>
      )}
      <div className="pt-1"><Link to="/parametres?tab=audit" className="text-xs font-medium text-primary hover:underline">Consulter la traçabilité</Link></div>
      <Dialog open={!!selected} onOpenChange={open => !open && setSelected(null)}><DialogContent className="max-w-xl"><DialogHeader><DialogTitle>Détail de l’activité</DialogTitle></DialogHeader>{selected && <div className="space-y-2 text-sm"><p><strong>Date :</strong> {new Date(selected.occurred_at).toLocaleString("fr-FR")}</p><p><strong>Personne :</strong> {selected.actor_label || "Utilisateur"}</p><p><strong>Espace :</strong> {selected.module_label}</p><p><strong>Action :</strong> {selected.action_label}</p><p><strong>Résumé :</strong> {selected.summary}</p>{selected.detail && <pre className="max-h-64 overflow-auto whitespace-pre-wrap break-words rounded-md bg-muted p-3 text-xs">{JSON.stringify(selected.detail,null,2)}</pre>}</div>}</DialogContent></Dialog>
    </CardContent>
  </Card>;
}
