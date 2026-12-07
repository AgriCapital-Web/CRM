import { useCallback, useEffect, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { History, RefreshCw, Info, ShieldAlert } from "lucide-react";
import { format } from "date-fns";
import { fr } from "date-fns/locale";
import { PERMISSIONS } from "@/lib/roles";
import { usePermissions } from "@/hooks/usePermissions";
import { useToast } from "@/hooks/use-toast";

type JournalRow = {
  id: string; occurred_at: string; actor_label: string; module_label: string;
  action_label: string; summary: string; detail?: { description?: string; cible?: string; statut?: string } | null;
};

export default function JournalAudit() {
  const { can } = usePermissions();
  const { toast } = useToast();
  const autorise = can(PERMISSIONS.VIEW_AUDIT);
  const [logs, setLogs] = useState<JournalRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [detail, setDetail] = useState<JournalRow | null>(null);
  const [page, setPage] = useState(0);
  const pageSize = 50;

  const load = useCallback(async () => {
    if (!autorise) { setLogs([]); setLoading(false); return; }
    setLoading(true);
    const { data, error } = await (supabase as any).rpc("activity_journal_history", { p_limit: pageSize, p_offset: page * pageSize });
    if (error) {
      setLogs([]);
      toast({ variant: "destructive", title: "Traçabilité indisponible", description: "Impossible de charger l'historique des actions." });
    } else setLogs((data || []) as JournalRow[]);
    setLoading(false);
  }, [autorise, toast, page]);

  useEffect(() => { void load(); }, [load]);

  if (!autorise) return <Card><CardContent className="flex flex-col items-center gap-3 py-12 text-center">
    <ShieldAlert className="h-10 w-10 text-muted-foreground" />
    <p className="font-medium">Accès restreint</p>
    <p className="max-w-sm text-sm text-muted-foreground">L'historique détaillé est réservé aux personnes autorisées.</p>
  </CardContent></Card>;

  return <div className="space-y-6">
    <Card>
      <CardHeader><div className="flex flex-wrap items-start justify-between gap-3">
        <div><CardTitle className="flex items-center gap-2"><History className="h-5 w-5" />Traçabilité des actions</CardTitle>
          <CardDescription>Historique des actions réalisées dans les espaces AgriCapital.</CardDescription></div>
        <Button variant="outline" onClick={() => void load()} disabled={loading}><RefreshCw className={`mr-2 h-4 w-4 ${loading ? "animate-spin" : ""}`} />Actualiser</Button>
      </div></CardHeader>
      <CardContent><div className="overflow-x-auto rounded-lg border">
        <Table><TableHeader><TableRow><TableHead>Date et heure</TableHead><TableHead>Personne</TableHead><TableHead>Espace</TableHead><TableHead>Action réalisée</TableHead><TableHead className="text-right">Détail</TableHead></TableRow></TableHeader>
          <TableBody>{logs.map(log => <TableRow key={log.id}>
            <TableCell className="whitespace-nowrap text-sm">{format(new Date(log.occurred_at), "dd/MM/yyyy HH:mm", { locale: fr })}</TableCell>
            <TableCell className="text-sm">{log.actor_label || "Utilisateur"}</TableCell>
            <TableCell><Badge variant="outline">{log.module_label}</Badge></TableCell>
            <TableCell className="min-w-[220px] text-sm">{log.summary || log.action_label}</TableCell>
            <TableCell className="text-right"><Button size="icon" variant="ghost" aria-label="Afficher le détail" title="Afficher le détail" onClick={() => setDetail(log)}><Info className="h-4 w-4" /></Button></TableCell>
          </TableRow>)}
          {!loading && logs.length === 0 && <TableRow><TableCell colSpan={5} className="py-8 text-center text-muted-foreground">Aucune action enregistrée.</TableCell></TableRow>}</TableBody>
        </Table>
      </div>
        <div className="mt-4 flex flex-wrap items-center justify-between gap-3">
          <p className="text-sm text-muted-foreground">Page {page + 1} · {logs.length} action(s) affichée(s)</p>
          <div className="flex gap-2">
            <Button type="button" variant="outline" size="sm" onClick={() => setPage(current => Math.max(0, current - 1))} disabled={loading || page === 0}>Précédent</Button>
            <Button type="button" variant="outline" size="sm" onClick={() => setPage(current => current + 1)} disabled={loading || logs.length < pageSize}>Suivant</Button>
          </div>
        </div>
      </CardContent>
    </Card>
    <Dialog open={!!detail} onOpenChange={open => !open && setDetail(null)}>
      <DialogContent className="max-h-[85vh] max-w-xl overflow-y-auto">
        <DialogHeader><DialogTitle>Détail de l'action</DialogTitle></DialogHeader>
        {detail && <div className="space-y-3 text-sm">
          <p><b>Date :</b> {format(new Date(detail.occurred_at), "dd MMMM yyyy à HH:mm:ss", { locale: fr })}</p>
          <p><b>Personne :</b> {detail.actor_label}</p><p><b>Espace :</b> {detail.module_label}</p>
          <p><b>Action :</b> {detail.summary}</p>
          {detail.detail?.description && <p><b>Précision :</b> {detail.detail.description}</p>}
          {detail.detail?.statut && <p><b>État :</b> {detail.detail.statut}</p>}
        </div>}
      </DialogContent>
    </Dialog>
  </div>;
}
