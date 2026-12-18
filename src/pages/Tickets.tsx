import { useState, useEffect } from "react";
import { useSearchParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import { formatUserShortName, formatTablePersonName } from "@/lib/utils";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { useRealtime } from "@/hooks/useRealtime";
import { useToast } from "@/hooks/use-toast";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { AlertCircle, Plus, Eye } from "lucide-react";
import TicketForm from "@/components/forms/TicketForm";
import { getSafeErrorMessage } from "@/lib/safeError";
import { usePermissions } from "@/hooks/usePermissions";
import TableSearchInput from "@/components/common/TableSearchInput";

const Tickets = () => {
  const [tickets, setTickets] = useState<any[]>([]);
  const [dialogOpen, setDialogOpen] = useState(false);
  const [selectedTicket, setSelectedTicket] = useState<any>(null);
  const [search, setSearch] = useState("");
  const [searchParams] = useSearchParams();
  const { toast } = useToast();
  const { can } = usePermissions();
  const canCreate = can("tickets.create");
  const canUpdate = can("tickets.update");

  const fetchTickets = async () => {
    try {
      const { data, error } = await (supabase as any)
        .from("tickets_techniques")
        .select(`
          *,
          plantation:plantations(id_unique, nom_plantation),
          cree_par_profile:profiles!tickets_techniques_cree_par_fkey(nom_complet),
          assigne_a_profile:profiles!tickets_techniques_assigne_a_fkey(nom_complet)
        `)
        .order("created_at", { ascending: false });
      if (error) throw error;
      setTickets(data || []);
      const requestedId = searchParams.get("ticket");
      if (requestedId) {
        const found = (data || []).find((t: any) => t.id === requestedId);
        if (found) { setSelectedTicket(found); setDialogOpen(true); }
      } else if (searchParams.get("create") === "1" && canCreate) {
        setSelectedTicket(null);
        setDialogOpen(true);
      }
    } catch (error: any) {
      console.error("[AgriCapital] Support: chargement des tickets impossible", error);
      toast({ variant: "destructive", title: "Chargement du support impossible", description: getSafeErrorMessage(error) });
    }
  };

  useEffect(() => {
    fetchTickets();
  }, [searchParams]);

  useRealtime({ table: "tickets_techniques", onChange: fetchTickets });

  const filteredTickets = tickets.filter((ticket) =>
    JSON.stringify(ticket).toLowerCase().includes(search.trim().toLowerCase())
  );

  const getPrioriteColor = (priorite: string) => {
    switch (priorite) {
      case "urgente": return "bg-red-500";
      case "haute": return "bg-orange-500";
      case "moyenne": return "bg-yellow-500";
      case "basse": return "bg-blue-500";
      default: return "bg-gray-500";
    }
  };

  const getStatutColor = (statut: string) => {
    switch (statut) {
      case "ouvert": return "bg-blue-500";
      case "en_cours": return "bg-yellow-500";
      case "resolu": return "bg-green-500";
      case "ferme": return "bg-gray-500";
      default: return "bg-gray-500";
    }
  };

  return (
    <ProtectedRoute>
      <MainLayout>
        <div className="space-y-4 sm:space-y-6">
          <div className="flex min-w-0 items-center justify-between gap-2">
            <div className="flex min-w-0 items-center gap-2 sm:gap-3">
              <AlertCircle className="h-6 w-6 shrink-0 text-primary sm:h-8 sm:w-8" />
              <h1 className="whitespace-nowrap text-2xl font-bold tracking-tight sm:text-3xl">Support</h1>
            </div>
            <Dialog open={dialogOpen} onOpenChange={setDialogOpen}>
              {canCreate && (
                <DialogTrigger asChild>
                  <Button onClick={() => setSelectedTicket(null)}>
                    <Plus className="h-4 w-4 mr-2" />
                    Nouvelle demande
                  </Button>
                </DialogTrigger>
              )}
              <DialogContent className="max-w-2xl max-h-[90vh] overflow-y-auto">
                <DialogHeader>
                  <DialogTitle>
                    {selectedTicket ? (canUpdate ? "Modifier le Ticket" : "Voir le Ticket") : "Créer un Ticket"}
                  </DialogTitle>
                </DialogHeader>
                <TicketForm
                  ticket={selectedTicket}
                  onSuccess={() => {
                    setDialogOpen(false);
                    setSelectedTicket(null);
                    fetchTickets();
                  }}
                  onCancel={() => setDialogOpen(false)}
                  readOnly={!!selectedTicket && !canUpdate}
                />
              </DialogContent>
            </Dialog>
          </div>

          <Card>
            <CardHeader>
              <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
                <CardTitle>Demandes clients</CardTitle>
                <TableSearchInput value={search} onChange={setSearch} placeholder="Rechercher un ticket…" />
              </div>
            </CardHeader>
            <CardContent className="min-w-0">
              <div className="w-full min-w-0 overflow-x-auto">
              <Table searchable={false} className="min-w-[820px] responsive-data-table">
                <TableHeader>
                  <TableRow>
                    <TableHead>Date</TableHead>
                    <TableHead>Titre</TableHead>
                    <TableHead>Plantation</TableHead>
                    <TableHead>Priorité</TableHead>
                    <TableHead>Statut</TableHead>
                    <TableHead>Créé par</TableHead>
                    <TableHead>Assigné à</TableHead>
                    <TableHead>Actions</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {filteredTickets.map((ticket) => (
                    <TableRow key={ticket.id} role="button" tabIndex={0} aria-label={`Ouvrir la fiche ticket ${ticket.titre || ""}`} onClick={() => { setSelectedTicket(ticket); setDialogOpen(true); }} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); setSelectedTicket(ticket); setDialogOpen(true); } }} className="cursor-pointer hover:bg-muted/60 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                      <TableCell>{new Date(ticket.created_at).toLocaleDateString("fr-FR")}</TableCell>
                      <TableCell className="font-medium">{ticket.titre}</TableCell>
                      <TableCell>{ticket.plantation?.nom_plantation || "N/A"}</TableCell>
                      <TableCell>
                        <Badge className={getPrioriteColor(ticket.priorite)}>
                          {ticket.priorite}
                        </Badge>
                      </TableCell>
                      <TableCell>
                        <Badge className={getStatutColor(ticket.statut)}>
                          {ticket.statut?.replace("_", " ")}
                        </Badge>
                      </TableCell>
                      <TableCell>{formatTablePersonName(ticket.cree_par_profile?.nom_complet || "N/A")}</TableCell>
                      <TableCell>{formatTablePersonName(ticket.assigne_a_profile?.nom_complet || "Non assigné")}</TableCell>
                      <TableCell onClick={(event) => event.stopPropagation()}>
                        <Button
                          variant="ghost"
                          size="sm"
                          onClick={() => {
                            setSelectedTicket(ticket);
                            setDialogOpen(true);
                          }}
                        >
                          <Eye className="h-4 w-4" />
                        </Button>
                      </TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
              </div>
            </CardContent>
          </Card>
        </div>
      </MainLayout>
    </ProtectedRoute>
  );
};

export default Tickets;
