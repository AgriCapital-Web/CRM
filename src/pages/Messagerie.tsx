import { useEffect, useMemo, useRef, useState } from "react";
import { formatStructuredPersonName } from "@/lib/utils";
import { ArrowLeft, MessageSquare, Search, Loader2 } from "lucide-react";
import { useSearchParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import ClientMessagingPanel from "@/components/clients/ClientMessagingPanel";
import { supabase } from "@/integrations/supabase/client";
import { Input } from "@/components/ui/input";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { usePermissions } from "@/hooks/usePermissions";

type ClientRow = {
  id: string;
  nom_complet: string | null;
  nom: string | null;
  prenoms: string | null;
  telephone: string | null;
  type_client: string | null;
  type_client_foncier: string | null;
  proprietaire_id: string | null;
};

type RecentMessage = {
  id: string;
  client_id: string;
  auteur_type: string;
  auteur_nom: string | null;
  message: string;
  lu: boolean;
  created_at: string;
  clients?: ClientRow | null;
};

const typeLabel = (c?: ClientRow | null) => {
  if (!c) return "Client";
  if (c.proprietaire_id && c.type_client === "beneficiaire_particulier") return "Propriétaire · Bénéficiaire";
  if (c.proprietaire_id) return "Propriétaire foncier";
  if (c.type_client === "beneficiaire_particulier") return "Bénéficiaire particulier";
  return "Client";
};

const initials = (name: string) => name.split(/\s+/).filter(Boolean).slice(0, 2).map(part => part[0]?.toUpperCase()).join("") || "?";
const shortTime = (iso?: string) => {
  if (!iso) return "";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  const now = new Date();
  if (d.toDateString() === now.toDateString()) return d.toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" });
  const yesterday = new Date(now); yesterday.setDate(now.getDate() - 1);
  if (d.toDateString() === yesterday.toDateString()) return "Hier";
  return d.toLocaleDateString("fr-FR", { day: "2-digit", month: "2-digit" });
};

export default function Messagerie() {
  const { can } = usePermissions();
  const [params, setParams] = useSearchParams();
  const [selected, setSelected] = useState<ClientRow | null>(null);
  const [clients, setClients] = useState<ClientRow[]>([]);
  const [recent, setRecent] = useState<RecentMessage[]>([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const [unreadByClient, setUnreadByClient] = useState<Record<string, number>>({});
  const [query, setQuery] = useState("");
  const [loadingClients, setLoadingClients] = useState(false);
  const [mobileConversation, setMobileConversation] = useState(Boolean(params.get("client")));
  const clientsRequestId = useRef(0);

  const loadRecent = async () => {
    const [{ data }, { data: unreadRows, error: unreadRowsError }, { count, error: unreadError }] = await Promise.all([
      (supabase as any).from("portail_messages")
        .select("id,client_id,auteur_type,auteur_nom,message,lu,created_at,clients(id,nom_complet,nom,prenoms,telephone,type_client,type_client_foncier,proprietaire_id)")
        .order("created_at", { ascending: false })
        .limit(100),
      (supabase as any).from("portail_messages")
        .select("id,client_id")
        .eq("auteur_type", "client")
        .or("lu.eq.false,lu.is.null"),
      (supabase as any).from("portail_messages")
        .select("id", { count: "exact", head: true })
        .eq("auteur_type", "client")
        .or("lu.eq.false,lu.is.null"),
    ]);
    setRecent((data || []) as RecentMessage[]);
    if (!unreadRowsError) {
      const counts: Record<string, number> = {};
      (unreadRows || []).forEach((row: any) => { counts[row.client_id] = (counts[row.client_id] || 0) + 1; });
      setUnreadByClient(counts);
    }
    if (!unreadError) setUnreadCount(count || 0);
  };

  // Recherche côté serveur uniquement : jamais de liste complète (100 000 clients possibles).
  const SEARCH_LIMIT = 40;
  const loadClients = async (term: string) => {
    const requestId = ++clientsRequestId.current;
    const q = term.replace(/[^\p{L}\p{N}\s+\-_.']/gu, "").trim();
    if (q.length < 2) { setClients([]); setLoadingClients(false); return; }
    setLoadingClients(true);
    try {
      const { data, error } = await (supabase as any)
        .from("clients")
        .select("id,nom_complet,nom,prenoms,telephone,type_client,type_client_foncier,proprietaire_id")
        .or(`nom_complet.ilike.%${q}%,nom.ilike.%${q}%,prenoms.ilike.%${q}%,telephone.ilike.%${q}%,id_unique.ilike.%${q}%`)
        .order("nom_complet", { ascending: true })
        .limit(SEARCH_LIMIT);
      if (error) throw error;
      if (requestId === clientsRequestId.current) setClients((data || []) as ClientRow[]);
    } catch (error) {
      console.error("Recherche client messagerie:", error);
      if (requestId === clientsRequestId.current) setClients([]);
    } finally {
      if (requestId === clientsRequestId.current) setLoadingClients(false);
    }
  };

  const loadSelected = async (id: string) => {
    const { data } = await (supabase as any)
      .from("clients")
      .select("id,nom_complet,nom,prenoms,telephone,type_client,type_client_foncier,proprietaire_id")
      .eq("id", id)
      .maybeSingle();
    if (data) setSelected(data as ClientRow);
  };

  useEffect(() => {
    void loadRecent();
    const channel = supabase.channel("crm-messaging-index")
      .on("postgres_changes", { event: "*", schema: "public", table: "portail_messages" }, () => { void loadRecent(); })
      .subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, []);

  useEffect(() => {
    const clientId = params.get("client");
    if (!clientId) {
      setMobileConversation(false);
      return;
    }
    setMobileConversation(true);
    if (selected?.id !== clientId) void loadSelected(clientId);
  }, [params, selected?.id]);

  useEffect(() => {
    if (!query.trim()) { clientsRequestId.current++; setClients([]); setLoadingClients(false); return; }
    const timer = window.setTimeout(() => void loadClients(query), 300);
    return () => window.clearTimeout(timer);
  }, [query]);

  const choose = (client: ClientRow) => {
    setSelected(client);
    setParams({ client: client.id });
    setMobileConversation(true);
  };

  const recentByClient = useMemo(() => {
    const map = new Map<string, RecentMessage>();
    recent.forEach((message) => {
      if (!map.has(message.client_id)) map.set(message.client_id, message);
    });
    return map;
  }, [recent]);

  // Sans recherche : uniquement les conversations récentes (nombre limité). Avec recherche : résultats serveur.
  const searching = query.trim().length > 0;
  const orderedClients = useMemo(() => {
    if (searching) return clients;
    const seen = new Set<string>();
    const list: ClientRow[] = [];
    for (const message of recent) {
      if (seen.has(message.client_id) || !message.clients) continue;
      seen.add(message.client_id);
      list.push(message.clients);
      if (list.length >= 40) break;
    }
    return list;
  }, [clients, recent, searching]);

  if (!can("messagerie.view")) {
    return <ProtectedRoute requiredPermission={"messagerie.view" as any}><MainLayout><Card><CardContent className="p-6 text-center">Accès non autorisé.</CardContent></Card></MainLayout></ProtectedRoute>;
  }

  return (
    <ProtectedRoute requiredPermission={"messagerie.view" as any}>
      <MainLayout>
        <section className="messaging-page flex min-h-0 min-w-0 flex-col">
          <div className="grid h-[calc(100dvh-7.5rem)] min-h-[420px] min-w-0 grid-cols-1 overflow-hidden rounded-xl border border-[#B7C8BE] bg-card lg:grid-cols-[minmax(260px,340px)_minmax(0,1fr)]">
            <aside className={`messaging-contacts min-h-0 min-w-0 flex-col border-r border-[#B7C8BE] ${mobileConversation ? "hidden lg:flex" : "flex"}`}>
              <div className="flex items-center gap-2 bg-[#176B45] px-3 py-2.5 text-white">
                <MessageSquare className="h-5 w-5 shrink-0" />
                <h1 className="text-xl sm:text-2xl min-w-0 flex-1 truncate text-base font-semibold">Messagerie</h1>
                {unreadCount > 0 && <span className="rounded-full bg-white px-2 py-0.5 text-xs font-bold text-[#176B45]" aria-label={`${unreadCount} messages non lus`}>{unreadCount}</span>}
              </div>
              <div className="relative border-b border-[#B7C8BE] p-2">
                <Search className="pointer-events-none absolute left-5 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
                <Input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Rechercher un client (nom, téléphone)" className="rounded-full bg-muted/50 pl-9" aria-label="Rechercher un client" />
              </div>
              <div className="min-h-0 flex-1 overflow-y-auto">
                {searching && loadingClients && clients.length === 0 ? (
                  <div className="flex items-center justify-center gap-2 p-6 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" />Chargement…</div>
                ) : orderedClients.length === 0 ? (
                  <div className="p-6 text-center text-sm text-muted-foreground">{searching ? (query.trim().length < 2 ? "Saisissez au moins 2 caractères." : "Aucun client trouvé.") : "Aucune conversation. Recherchez un client pour écrire."}</div>
                ) : orderedClients.map((client) => {
                  const active = selected?.id === client.id;
                  const name = formatStructuredPersonName(client.nom, client.prenoms);
                  const last = recentByClient.get(client.id);
                  const unread = unreadByClient[client.id] || 0;
                  return (
                    <button key={client.id} type="button" onClick={() => choose(client)} className={`flex w-full min-w-0 items-center gap-3 border-b border-border/60 px-3 py-2.5 text-left transition-colors hover:bg-muted/60 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#176B45] ${active ? "bg-[#176B45]/10" : ""}`}>
                      <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-[#176B45]/15 text-sm font-semibold text-[#176B45]">{initials(name)}</span>
                      <span className="min-w-0 flex-1">
                        <span className="flex items-baseline justify-between gap-2">
                          <span className="truncate text-sm font-semibold">{name}</span>
                          <span className={`shrink-0 text-xs ${unread ? "font-semibold text-[#176B45]" : "text-muted-foreground"}`}>{shortTime(last?.created_at)}</span>
                        </span>
                        <span className="flex items-center justify-between gap-2">
                          <span className="truncate text-xs text-muted-foreground">{last ? `${last.auteur_type === "client" ? "" : "Vous : "}${last.message}` : (client.telephone || typeLabel(client))}</span>
                          {unread > 0 && <span className="flex h-5 min-w-5 shrink-0 items-center justify-center rounded-full bg-[#176B45] px-1.5 text-xs font-bold text-white" aria-label={`${unread} messages non lus`}>{unread}</span>}
                        </span>
                      </span>
                    </button>
                  );
                })}
              </div>
            </aside>

            <div className={`messaging-conversation min-h-0 min-w-0 flex-col ${mobileConversation ? "flex" : "hidden lg:flex"}`}>
              {selected ? (
                <>
                  <header className="flex min-w-0 items-center gap-2 bg-[#176B45] px-2 py-2 text-white sm:px-3">
                    <Button variant="ghost" size="icon" className="h-9 w-9 shrink-0 text-white hover:bg-white/15 hover:text-white lg:hidden" onClick={() => { setMobileConversation(false); setParams({}); }} aria-label="Retour"><ArrowLeft className="h-5 w-5" /></Button>
                    <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-white/20 text-xs font-semibold">{initials(formatStructuredPersonName(selected.nom, selected.prenoms))}</span>
                    <div className="min-w-0 flex-1">
                      <p className="truncate text-sm font-semibold leading-tight">{formatStructuredPersonName(selected.nom, selected.prenoms)}</p>
                      <p className="truncate text-xs leading-tight text-white/80">{selected.telephone || typeLabel(selected)}</p>
                    </div>
                  </header>
                  <div className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden bg-[#f4f7f5] p-2">
                    <ClientMessagingPanel key={selected.id} clientId={selected.id} />
                  </div>
                </>
              ) : (
                <div className="flex flex-1 flex-col items-center justify-center bg-[#f4f7f5] px-5 py-10 text-center text-muted-foreground">
                  <span className="mb-3 flex h-14 w-14 items-center justify-center rounded-full bg-[#176B45]/10 text-[#176B45]"><MessageSquare className="h-6 w-6" /></span>
                  <p className="text-sm font-medium">Sélectionnez une conversation</p>
                </div>
              )}
            </div>
          </div>
        </section>
      </MainLayout>
    </ProtectedRoute>
  );
}
