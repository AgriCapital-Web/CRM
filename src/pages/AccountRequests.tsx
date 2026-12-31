import { useState, useEffect } from "react";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { useToast } from "@/hooks/use-toast";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Badge } from "@/components/ui/badge";
import { Textarea } from "@/components/ui/textarea";
import { Label } from "@/components/ui/label";
import { CheckCircle, XCircle, Eye, Trash2, FileText } from "lucide-react";
import { getSafeErrorMessage } from "@/lib/safeError";
import { SignedImg } from "@/hooks/useSignedUrl";
import { formatStructuredPersonName, formatStructuredTablePersonName, formatUserShortName } from "@/lib/utils";
import TableSearchInput from "@/components/common/TableSearchInput";
import { GenderAvatar } from "@/components/common/GenderAvatar";

const AccountRequests = () => {
  const [requests, setRequests] = useState<any[]>([]);
  const [selectedRequest, setSelectedRequest] = useState<any>(null);
  const [selectedRecruiterName, setSelectedRecruiterName] = useState("");
  const [dialogOpen, setDialogOpen] = useState(false);
  const [rejectReason, setRejectReason] = useState("");
  const [actionType, setActionType] = useState<"approve" | "reject" | "delete" | null>(null);
  const [busy, setBusy] = useState(false);
  const [search, setSearch] = useState("");
  const { user } = useAuth();
  const { capabilities } = usePermissions();
  const { toast } = useToast();

  useEffect(() => {
    if (capabilities.manageAccountRequests) {
      fetchRequests();
    }
  }, [capabilities.manageAccountRequests]);

  useEffect(() => {
    let active = true;
    const userId = selectedRequest?.recruteur_user_id;
    if (!userId) { setSelectedRecruiterName(""); return () => { active = false; }; }
    void (async () => {
      const { data } = await (supabase as any).from("profiles").select("nom_complet,poste").eq("user_id", userId).maybeSingle();
      if (active) setSelectedRecruiterName(data ? `${data.nom_complet || "Collaborateur"} · ${data.poste || ""}` : "Collaborateur non trouvé");
    })();
    return () => { active = false; };
  }, [selectedRequest?.recruteur_user_id]);

  const fetchRequests = async () => {
    const { data, error } = await (supabase as any)
      .from('account_requests')
      .select('*')
      .order('created_at', { ascending: false });

    if (error) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
      return;
    }

    setRequests(data || []);
  };

  const handleAction = async () => {
    if (!selectedRequest || !user) return;
    setBusy(true);
    try {
      const { data, error } = await supabase.functions.invoke('approve-account-request', {
        body: {
          request_id: selectedRequest.id,
          action: actionType,
          motif_rejet: actionType === 'reject' ? rejectReason : undefined,
        },
      });
      let payload: any = data;
      if (error && typeof (error as any).context?.json === "function") {
        try { payload = await (error as any).context.json(); } catch { /* Réponse non JSON. */ }
      }
      if (error || payload?.error) {
        const message = payload?.error || payload?.message || error?.message || "L'approbation n'a pas abouti.";
        const step = payload?.step ? ` (étape : ${payload.step})` : "";
        throw new Error(`${message}${step}`);
      }

      if (actionType === 'approve' && payload?.resumed === true) {
        toast({ title: "Contrat finalisé", description: "Le PDF signé et validé par la Direction est maintenant lié au compte utilisateur." });
      } else if (actionType === 'approve') {
        const delivery = payload?.welcome_delivery;
        const smsSent = delivery?.sms_sent === true;
        const emailSent = delivery?.email_sent === true;
        const notificationSummary = [
          smsSent ? "SMS de bienvenue envoyé." : "SMS non confirmé.",
          emailSent ? "E-mail envoyé." : "E-mail non confirmé.",
        ].join(" ");

        toast({
          title: "Demande approuvée",
          description: [
            payload?.temp_password
              ? `Compte créé. Mot de passe initial : ${payload.temp_password}`
              : `Accès activé (rôle : ${payload?.role}). L'utilisateur peut se connecter avec son identifiant.`,
            notificationSummary,
          ].join(" "),
          variant: smsSent ? "default" : "destructive",
          duration: 15000,
        });
      } else if (actionType === 'reject') {
        toast({ title: "Demande rejetée", description: "La demande a été rejetée." });
      } else {
        toast({ title: "Demande supprimée" });
      }

      fetchRequests();
      setDialogOpen(false);
      setRejectReason("");
      setActionType(null);
    } catch (error: any) {
      const message = error instanceof Error && error.message ? error.message : getSafeErrorMessage(error);
      toast({ variant: "destructive", title: "Erreur", description: message });
    } finally {
      setBusy(false);
    }
  };

  const filteredRequests = requests.filter((request) =>
    JSON.stringify(request).toLowerCase().includes(search.trim().toLowerCase())
  );

  const getStatusBadge = (status: string) => {
    switch (status) {
      case 'en_attente':
        return <Badge variant="outline">En attente</Badge>;
      case 'approuve':
        return <Badge className="bg-green-500">Approuvé</Badge>;
      case 'rejete':
        return <Badge variant="destructive">Rejeté</Badge>;
      default:
        return null;
    }
  };

  if (!capabilities.manageAccountRequests) {
    return (
      <div className="p-8 text-center">
        
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <h1 className="text-xl sm:text-2xl font-bold">Demandes de compte</h1>
      </div>

      <Card>
        <CardHeader>
          
          <TableSearchInput value={search} onChange={setSearch} placeholder="Rechercher une demande" />
        </CardHeader>
        <CardContent>
          <div className="overflow-x-auto"><Table searchable={false} className="sm:min-w-[940px]">
            <TableHeader>
              <TableRow>
                <TableHead>Date</TableHead>
                <TableHead>Nom</TableHead>
                <TableHead>Genre</TableHead>
                <TableHead>Email</TableHead>
                
                <TableHead>Poste</TableHead>
                <TableHead>Rôle</TableHead>
                <TableHead>Statut</TableHead>
                <TableHead>Actions</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {filteredRequests.map((request) => (
                <TableRow key={request.id} role="button" tabIndex={0} aria-label={`Ouvrir la demande ${request.id}`} onClick={() => setSelectedRequest(request)} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); setSelectedRequest(request); } }} className="cursor-pointer hover:bg-muted/60 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary">
                  <TableCell>
                    {new Date(request.created_at).toLocaleDateString('fr-FR')}
                  </TableCell>
                  <TableCell>{formatStructuredTablePersonName(request.nom,request.prenoms,request.nom_complet)}</TableCell>
                  <TableCell>{request.genre === "F" ? "F" : request.genre === "M" ? "M" : "—"}</TableCell>
                  <TableCell>{request.email}</TableCell>
                  
                  <TableCell>{request.poste_souhaite}</TableCell>
                  <TableCell>{request.role_souhaite}</TableCell>
                  <TableCell>{getStatusBadge(request.statut)}</TableCell>
                  <TableCell>
                    <div className="flex gap-2">
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => {
                          setSelectedRequest(request);
                          setActionType(null);
                          setDialogOpen(true);
                        }}
                      >
                        <Eye className="h-4 w-4" />
                      </Button>
                      {request.statut === 'en_attente' && (
                        <>
                          <Button
                            variant="ghost"
                            size="sm"
                            onClick={() => {
                              setSelectedRequest(request);
                              setActionType('approve');
                              setDialogOpen(true);
                            }}
                          >
                            <CheckCircle className="h-4 w-4 text-green-500" />
                          </Button>
                          <Button
                            variant="ghost"
                            size="sm"
                            onClick={() => {
                              setSelectedRequest(request);
                              setActionType('reject');
                              setDialogOpen(true);
                            }}
                          >
                            <XCircle className="h-4 w-4 text-red-500" />
                          </Button>
                        </>
                      )}
                      {request.statut === 'approuve' && request.contract_required === true && request.contract_generation_status !== 'finalized' && (
                        <Button
                          variant="ghost"
                          size="sm"
                          title="Reprendre la finalisation du contrat"
                          aria-label="Reprendre la finalisation du contrat"
                          onClick={() => {
                            setSelectedRequest(request);
                            setActionType('approve');
                            setDialogOpen(true);
                          }}
                        >
                          <FileText className="h-4 w-4 text-primary" />
                        </Button>
                      )}
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => {
                          setSelectedRequest(request);
                          setActionType('delete');
                          setDialogOpen(true);
                        }}
                      >
                        <Trash2 className="h-4 w-4 text-destructive" />
                      </Button>
                    </div>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table></div>
        </CardContent>
      </Card>

      <Dialog open={dialogOpen} onOpenChange={setDialogOpen}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>
              {actionType === 'approve' ? (selectedRequest?.statut === 'approuve' ? 'Finaliser le contrat' : 'Approuver la demande') : 
               actionType === 'reject' ? 'Rejeter la demande' :
               actionType === 'delete' ? 'Supprimer la demande' :
               'Détails de la demande'}
            </DialogTitle>
          </DialogHeader>

          {selectedRequest && (
            <div className="space-y-4">
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <div>
                  <Label>Nom et prénom</Label>
                  <p className="text-sm">{selectedRequest.nom||selectedRequest.prenoms?formatStructuredPersonName(selectedRequest.nom,selectedRequest.prenoms):formatUserShortName(selectedRequest.nom_complet)}</p>
                </div>
                <div>
                  <Label>Genre</Label>
                  <p className="text-sm">{selectedRequest.genre === "F" ? "Féminin (F)" : selectedRequest.genre === "M" ? "Masculin (M)" : "Non renseigné"}</p>
                </div>
                <div>
                  <Label>Email</Label>
                  <p className="text-sm">{selectedRequest.email}</p>
                </div>
                <div>
                  <Label>Téléphone</Label>
                  <p className="text-sm">{selectedRequest.telephone || [selectedRequest.telephone_indicatif, selectedRequest.telephone_local].filter(Boolean).join(" ") || "—"}</p>
                </div>
                <div>
                  <Label>Poste souhaité</Label>
                  <p className="text-sm">{selectedRequest.poste_souhaite}</p>
                </div>
                <div>
                  <Label>Rôle souhaité</Label>
                  <p className="text-sm">{selectedRequest.role_souhaite}</p>
                </div>
                <div>
                  <Label>Identifiant de connexion</Label>
                  <p className="text-sm font-mono">{selectedRequest.username || '—'}</p>
                </div>
                <div>
                  <Label>Département</Label>
                  <p className="text-sm">{selectedRequest.departement || 'N/A'}</p>
                </div>
              </div>

              <div>
                <Label>Justification</Label>
                <p className="text-sm mt-1">{selectedRequest.justification}</p>
              </div>

              {!selectedRequest.photo_url && <div><Label>Avatar</Label><GenderAvatar gender={selectedRequest.genre} className="mt-2 h-20 w-20" /></div>}
              {selectedRequest.photo_url && (
                <div>
                  <Label>Photo</Label>
                  <SignedImg
                    bucket={String(selectedRequest.photo_url).startsWith("profiles/") ? "photos-profils" : String(selectedRequest.photo_url).startsWith("pending/") ? "account-request-photos" : "documents"}
                    value={selectedRequest.photo_url}
                    alt="Photo"
                    className="w-32 h-32 object-cover rounded-full mt-2"
                  />
                </div>
              )}

              <div className="space-y-3 rounded-lg border p-3">
                <Label>Pièce d'identité</Label>
                <p className="text-sm">Type : {selectedRequest.type_piece_identite || "—"} · Numéro : {selectedRequest.numero_piece_identite || "—"}</p>
                <p className="text-sm">Naissance : {selectedRequest.date_naissance || "—"} · {selectedRequest.lieu_naissance || "—"}</p>
                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                  <div><Label>Recto</Label>{selectedRequest.piece_identite_recto_url ? <SignedImg bucket="account-request-photos" value={selectedRequest.piece_identite_recto_url} alt="Recto de la pièce d'identité" className="mt-2 max-h-56 w-full rounded-md border object-contain"/> : <p className="text-xs text-muted-foreground">Non fourni</p>}</div>
                  <div><Label>Verso</Label>{selectedRequest.piece_identite_verso_url ? <SignedImg bucket="account-request-photos" value={selectedRequest.piece_identite_verso_url} alt="Verso de la pièce d'identité" className="mt-2 max-h-56 w-full rounded-md border object-contain"/> : <p className="text-xs text-muted-foreground">Non fourni</p>}</div>
                </div>
                <p className="text-sm">Recruteur : {selectedRecruiterName || selectedRequest.recruteur_user_id || "—"}</p>
              </div>

              {actionType === 'approve' && (
                <div className="rounded-lg border bg-muted/30 p-3">
                  <Label>{selectedRequest.statut === 'approuve' ? "Finalisation contractuelle" : "Accès automatique"}</Label>
                  <p className="mt-1 text-sm">
                    {selectedRequest.statut === 'approuve'
                      ? "Le compte est déjà approuvé. Cette action reprend uniquement la génération ou l'archivage du contrat, puis ajoute le visa de Direction et le cachet AgriCapital."
                      : <>Le rôle sera attribué automatiquement à partir du poste demandé : <span className="font-semibold">{selectedRequest.role_souhaite || "à déterminer"}</span>.</>}
                  </p>
                  
                </div>
              )}

              {actionType === 'delete' && (
                <p className="text-sm text-destructive">
                  Cette demande sera définitivement supprimée (ainsi que le compte non validé associé).
                </p>
              )}

              {actionType === 'reject' && (
                <div>
                  <Label>Motif du rejet *</Label>
                  <Textarea
                    value={rejectReason}
                    onChange={(e) => setRejectReason(e.target.value)}
                    rows={4}
                    placeholder="Expliquez pourquoi la demande est rejetée"
                  />
                </div>
              )}

              {actionType && (
                <div className="form-actions flex w-full gap-2">
                  <Button variant="outline" onClick={() => setDialogOpen(false)}>
                    Annuler
                  </Button>
                  <Button
                    onClick={handleAction}
                    disabled={busy || (actionType === 'reject' && !rejectReason)}
                    variant={actionType === 'approve' ? 'default' : 'destructive'}
                  >
                    {busy ? 'Traitement' : actionType === 'approve' ? (selectedRequest?.statut === 'approuve' ? 'Finaliser le contrat' : 'Approuver') : actionType === 'reject' ? 'Rejeter' : 'Supprimer'}
                  </Button>
                </div>
              )}
            </div>
          )}
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default AccountRequests;
