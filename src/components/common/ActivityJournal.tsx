import { useCallback, useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Clock3, History } from "lucide-react";
import { formatDistanceToNow } from "date-fns";
import { fr } from "date-fns/locale";

type Activity = { id: string; occurred_at: string; actor_label: string; module_label: string; action_label: string; summary: string };

export function ActivityJournal() {
  const { profile } = useAuth();
  const [items, setItems] = useState<Activity[]>([]);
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
        <div key={item.id} className="flex min-w-0 items-start justify-between gap-3 border-b pb-2 last:border-0 last:pb-0">
          <div className="min-w-0"><p className="truncate text-sm font-medium">{item.summary}</p><p className="text-xs text-muted-foreground">{item.actor_label} · {item.module_label}</p></div>
          <span className="flex shrink-0 items-center gap-1 whitespace-nowrap text-xs text-muted-foreground"><Clock3 className="h-3 w-3" />{formatDistanceToNow(new Date(item.occurred_at), { addSuffix: true, locale: fr })}</span>
        </div>
      )}
      <div className="pt-1"><Link to="/parametres?tab=audit" className="text-xs font-medium text-primary hover:underline">Consulter la traçabilité</Link></div>
    </CardContent>
  </Card>;
}
