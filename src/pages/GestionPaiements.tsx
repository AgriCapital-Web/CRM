import { useState, useMemo, useEffect } from "react";
import { useSearchParams } from "react-router-dom";
import MainLayout from "@/components/layout/MainLayout";
import ProtectedRoute from "@/components/auth/ProtectedRoute";
import { supabase } from "@/integrations/supabase/client";
import { PERMISSIONS } from "@/lib/roles";
import { useToast } from "@/hooks/use-toast";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import PaiementsAValider from "@/components/finance/PaiementsAValider";
import { useRealtime } from "@/hooks/useRealtime";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
  DialogFooter,
} from "@/components/ui/dialog";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import {
  CreditCard,
  Coins,
  ArrowRightLeft,
  CheckCircle,
  Loader2,
  TrendingUp,
  AlertTriangle,
  ArrowUpRight,
  ArrowDownLeft,
} from "lucide-react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { getSafeErrorMessage } from "@/lib/safeError";
import { formatStructuredPersonName } from "@/lib/utils";
import ClientPaymentWorkspace from "@/components/finance/ClientPaymentWorkspace";

interface Paiement {
  id: string;
  client_id: string;
  plantation_id: string;
  montant: number;
  montant_paye: number | null;
  type_paiement: string;
  statut: string;
  reference: string;
  date_paiement: string | null;
  created_at: string;
  metadata: any;
  clients?: { nom_complet: string; nom?: string | null; prenoms?: string | null; telephone: string; statut_global?: string; type_client?: string; is_internal?: boolean; contrat_solde_at?: string | null };
  plantations?: { id_unique: string; nom_plantation: string };
}

const GestionPaiements = () => {
  const { toast } = useToast();
  const [searchParams, setSearchParams] = useSearchParams();
  const requestedClientId = searchParams.get("client_id");
  const requestedAction = searchParams.get("action");
  const { can, capabilities } = usePermissions();
  const canFinancialOverview = capabilities.globalAdmin || can("finance.view") || can("paiements.view");
  const canViewClientMoney = canFinancialOverview;
  const canManageClientMoneyActions = capabilities.globalAdmin || can("clients.manage_money_actions");
  const canTransferPayment = canManageClientMoneyActions;
  const canRefundPayment = canManageClientMoneyActions;
  const canManage = canTransferPayment || canRefundPayment;
  const queryClient = useQueryClient();
  const [isTransferDialogOpen, setIsTransferDialogOpen] = useState(false);
  const [isRefundDialogOpen, setIsRefundDialogOpen] = useState(false);
  const [moneyConversionClient, setMoneyConversionClient] = useState<any>(null);
  const [moneyConversionDays, setMoneyConversionDays] = useState("1");
  const [moneyConversionLoading, setMoneyConversionLoading] = useState(false);
  const [loading, setLoading] = useState(false);

  // Transfer state
  const [sourcePhone, setSourcePhone] = useState("");
  const [targetAccount, setTargetAccount] = useState("");
  const [transferAmount, setTransferAmount] = useState("");
  const [transferNotes, setTransferNotes] = useState("");
  const [sourceClient, setSourceClient] = useState<any>(null);
  const [targetClient, setTargetClient] = useState<any>(null);

  // Refund state
  const [refundSourcePhone, setRefundSourcePhone] = useState("");
  const [refundPaiementId, setRefundPaiementId] = useState("");
  const [refundAmount, setRefundAmount] = useState("");
  const [refundNotes, setRefundNotes] = useState("");
  const [refundMode, setRefundMode] = useState("Mobile Money");
  const [refundNumero, setRefundNumero] = useState("");
  const [sourcePaiements, setSourcePaiements] = useState<Paiement[]>([]);


  // Realtime refresh: when a payment changes (webhooks / validation), refresh lists + stats
  useRealtime({
    table: 'paiements',
    event: '*',
    onChange: () => {
      queryClient.invalidateQueries({ queryKey: ['gestion-paiements'] });
      queryClient.invalidateQueries({ queryKey: ['gestion-paiements-clients'] });
      queryClient.invalidateQueries({ queryKey: ['clients-monnaie'] });
    }
  });

  // Monnaie client : solde calculé par le moteur financier centralisé.
  const { data: clientsMonnaie = [] } = useQuery({
    queryKey: ['clients-monnaie'],
    queryFn: async () => {
      const { data, error } = await (supabase as any)
        .from('v_monnaie_clients')
        .select('client_id,monnaie_client,clients(id,nom_complet,nom,prenoms,telephone)')
        .gt('monnaie_client', 0)
        .order('monnaie_client', { ascending: false })
        .limit(100);
      if (error) throw error;
      return (data || []).map((row: any) => ({
        id: row.client_id,
        nom_complet: row.clients?.nom_complet,
        nom: row.clients?.nom,
        prenoms: row.clients?.prenoms,
        telephone: row.clients?.telephone,
        monnaie: Number(row.monnaie_client || 0),
      }));
    },
    staleTime: 30_000,
    enabled: canViewClientMoney,
  });

  const { data: financeSynthese = [] } = useQuery({
    queryKey: ["gestion-paiements-finance-synthese"],
    queryFn: async () => {
      const { data, error } = await (supabase as any)
        .from("v_client_synthese")
        .select("client_id,compte_actif,montant_total_contrat,total_paye,reste_a_payer")
        .eq("compte_actif", true);
      if (error) throw error;
      return data || [];
    },
    staleTime: 30_000,
  });

  // Les indicateurs financiers portent sur les montants contractuels et encaissés,
  // jamais sur le nombre d'échéances ou de transactions.
  const stats = useMemo(() => {
    const caPrevisionnel = financeSynthese.reduce((sum: number, row: any) => sum + Number(row.montant_total_contrat || 0), 0);
    const montantTotal = financeSynthese.reduce((sum: number, row: any) => sum + Number(row.total_paye || 0), 0);
    const montantRestant = financeSynthese.reduce((sum: number, row: any) => sum + Number(row.reste_a_payer || 0), 0);
    const totalMonnaie = clientsMonnaie.reduce((sum, s: any) => sum + (s?.monnaie || 0), 0);

    return {
      caPrevisionnel,
      montantTotal,
      montantRestant,
      monnaieDisponible: totalMonnaie,
    };
  }, [financeSynthese, clientsMonnaie]);

  const formatMontant = (m: number) => {
    return new Intl.NumberFormat("fr-FR").format(m) + " F CFA";
  };

  const financialBlockReason = async (client:any): Promise<string | null> => {
    if (!client) return "Client introuvable.";
    if (client.type_client === "beneficiaire_particulier") return "Les bénéficiaires particuliers ne disposent pas d’actions financières.";
    const landRole = String(client.type_client_foncier || "").toLowerCase();
    const clientRole = String(client.type_client || "").toLowerCase();
    if (client.proprietaire_id || ["proprietaire_foncier", "propriétaire_foncier", "partenaire_foncier"].includes(landRole) || ["proprietaire_foncier", "propriétaire_foncier", "partenaire"].includes(clientRole)) {
      return "Les partenaires et propriétaires fonciers n’ont pas d’actions financières dans ce parcours.";
    }
    if (client.is_internal) return "Cet actif AgriCapital n’est pas encore transféré à un client.";
    const {data:summary,error} = await (supabase as any).from("v_client_synthese").select("montant_total_contrat,reste_a_payer").eq("client_id",client.id).maybeSingle();
    if (error) throw error;
    // Le timestamp peut concerner le contrat principal : les souscriptions additionnelles
    // restent autorisées tant que le solde financier global du client est positif.
    if (summary && Number(summary.montant_total_contrat||0)>0 && Number(summary.reste_a_payer||0)<=0) return "Le dossier financier du client est soldé : aucune action financière n’est autorisée.";
    if (!summary && client.contrat_solde_at) return "Le dossier financier du client est soldé : aucune action financière n’est autorisée.";
    return null;
  };

  // Search client by phone
  const searchClient = async (phone: string, target: 'source' | 'target') => {
    const safe = phone.replace(/[^\p{L}\p{N}\s+\-_.]/gu, "").trim();
    if (safe.length < 8) return;
    const { data, error } = await (supabase as any).from('clients')
      .select('id,nom_complet,nom,prenoms,telephone,id_unique,type_client,type_client_foncier,proprietaire_id,is_internal,contrat_solde_at,montant_total_contrat')
      .or(`telephone.ilike.%${safe}%,whatsapp.ilike.%${safe}%,id_unique.ilike.%${safe}%`)
      .eq('statut','actif').limit(10);
    if (error) { toast({variant:"destructive",title:"Recherche impossible",description:getSafeErrorMessage(error)}); return; }
    const candidate = (data||[])[0];
    if (!candidate) return;
    const blocked = await financialBlockReason(candidate);
    if (blocked) {
      if (target === "source") { setSourceClient(null); setSourcePaiements([]); } else setTargetClient(null);
      toast({variant:"destructive",title:"Action financière interdite",description:blocked});
      return;
    }
    if (target === 'source') {
      setSourceClient(candidate);
      const { data: paiements } = await (supabase as any).from('paiements').select('*').eq('client_id',candidate.id).eq('statut','valide').order('created_at',{ascending:false}).limit(10);
      setSourcePaiements(paiements || []);
    } else setTargetClient(candidate);
  };

  useEffect(() => {
    if (!requestedClientId || !["transfer", "refund"].includes(String(requestedAction))) return;
    let cancelled = false;
    void (async () => {
      const { data: client, error: clientError } = await (supabase as any)
        .from("clients")
        .select("id,nom_complet,nom,prenoms,telephone,id_unique,type_client,type_client_foncier,proprietaire_id,is_internal,contrat_solde_at,montant_total_contrat")
        .eq("id", requestedClientId)
        .maybeSingle();
      if (clientError) throw clientError;
      if (!client) throw new Error("Client introuvable.");
      const blocked = await financialBlockReason(client);
      if (blocked) throw new Error(blocked);
      const { data: payments, error: paymentsError } = await (supabase as any)
        .from("paiements")
        .select("*")
        .eq("client_id", client.id)
        .eq("statut", "valide")
        .order("created_at", { ascending: false })
        .limit(10);
      if (paymentsError) throw paymentsError;
      if (cancelled) return;
      setSourceClient(client);
      setSourcePhone(client.telephone || "");
      setRefundSourcePhone(client.telephone || "");
      setSourcePaiements(payments || []);
      if (requestedAction === "transfer") {
        setTargetClient(null);
        setTargetAccount("");
        setTransferAmount("");
        setTransferNotes("");
        setIsTransferDialogOpen(true);
      } else {
        const firstPayment = (payments || [])[0];
        setRefundPaiementId(firstPayment?.id || "");
        setRefundAmount(firstPayment ? String(firstPayment.montant_paye ?? firstPayment.montant ?? "") : "");
        setRefundNotes("");
        setRefundMode("Mobile Money");
        setRefundNumero("");
        setIsRefundDialogOpen(true);
      }
      setSearchParams({}, { replace: true });
    })().catch((error: any) => {
      if (!cancelled) toast({ variant: "destructive", title: "Action financière impossible", description: getSafeErrorMessage(error) });
      setSearchParams({}, { replace: true });
    });
    return () => { cancelled = true; };
  }, [requestedClientId, requestedAction]);

  const handleConvertMoneyToDays = async () => {
    if (!canManageClientMoneyActions || !moneyConversionClient || moneyConversionLoading) return;
    const days = Math.floor(Number(moneyConversionDays));
    if (!Number.isFinite(days) || days <= 0) {
      toast({ variant: "destructive", title: "Nombre de jours invalide", description: "Saisissez un nombre entier supérieur à zéro." });
      return;
    }
    setMoneyConversionLoading(true);
    try {
      const { data, error } = await (supabase as any).rpc("rachater_monnaie_client", {
        p_client_id: moneyConversionClient.id,
        p_jours: days,
      });
      if (error) throw error;
      toast({ title: "Conversion effectuée", description: `${days} jour(s) converti(s). Solde de monnaie restant : ${formatMontant(Number(data || 0))} F CFA.` });
      setMoneyConversionClient(null);
      setMoneyConversionDays("1");
      await queryClient.invalidateQueries({ queryKey: ["clients-monnaie"] });
      await queryClient.invalidateQueries({ queryKey: ["gestion-paiements-clients"] });
    } catch (error: any) {
      toast({ variant: "destructive", title: "Conversion impossible", description: getSafeErrorMessage(error) });
    } finally {
      setMoneyConversionLoading(false);
    }
  };

  // Handle transfer between accounts
  const handleTransfer = async () => {
    if (!sourceClient || !targetClient || !transferAmount) {
      toast({ variant: "destructive", title: "Erreur", description: "Veuillez remplir tous les champs" });
      return;
    }
    const amount = Number(transferAmount);
    if (!Number.isFinite(amount) || amount <= 0 || sourceClient.id === targetClient.id) {
      toast({ variant: "destructive", title: "Transfert invalide", description: "Le montant doit être positif et les deux comptes doivent être différents." });
      return;
    }
    if (loading) return;
    setLoading(true);

    try {
      const [sourceBlocked,targetBlocked] = await Promise.all([financialBlockReason(sourceClient),financialBlockReason(targetClient)]);
      if (sourceBlocked || targetBlocked) throw new Error(sourceBlocked || targetBlocked || "Action financière interdite.");

      // Enregistrer d’abord le transfert avec son identifiant pour pouvoir le compenser
      // si le paiement entrant échoue.
      const { data: transferRecord, error: transferError } = await supabase
        .from('transferts_paiements')
        .insert({
          client_source_id: sourceClient.id,
          client_dest_id: targetClient.id,
          montant: amount,
          motif: transferNotes
        })
        .select("id")
        .single();

      if (transferError) throw transferError;
      if (!transferRecord?.id) throw new Error("Le transfert n’a pas été confirmé par la base de données.");

      // Create new payment for target
      const { data: insertedPayment, error: insertError } = await supabase
        .from('paiements')
        .insert({
          client_id: targetClient.id,
          montant: amount,
          montant_paye: amount,
          type_paiement: 'MENSUALITE',
          statut: 'valide',
          mode_paiement: 'Transfert interne',
          reference: `TRF-${Date.now()}`,
          date_paiement: new Date().toISOString(),
          metadata: {
            transfert_entrant: {
              depuis: sourceClient.id,
              depuis_nom: formatStructuredPersonName(sourceClient.nom, sourceClient.prenoms),
              montant: amount,
              date: new Date().toISOString(),
              notes: transferNotes
            }
          }
        })
        .select("id")
        .single();

      if (insertError || !insertedPayment?.id) {
        const { error: rollbackError } = await supabase.from('transferts_paiements').delete().eq("id", transferRecord.id);
        if (rollbackError) {
          throw new Error(`Le paiement entrant n’a pas été créé (${insertError?.message || "aucun enregistrement retourné"}). Le transfert ${transferRecord.id} n’a pas pu être annulé automatiquement (${rollbackError.message}).`);
        }
        throw insertError || new Error("Le paiement entrant n’a pas été confirmé ; le transfert incomplet a été annulé.");
      }

      toast({
        title: "Transfert effectué",
        description: `${formatMontant(amount)} transféré de ${formatStructuredPersonName(sourceClient.nom, sourceClient.prenoms)} vers ${formatStructuredPersonName(targetClient.nom, targetClient.prenoms)}`
      });

      setIsTransferDialogOpen(false);
      resetForms();
      queryClient.invalidateQueries({ queryKey: ["gestion-paiements-clients"] });
    } catch (error: any) {
      toast({
        variant: "destructive",
        title: "Erreur",
        description: getSafeErrorMessage(error)
      });
    } finally {
      setLoading(false);
    }
  };

  // Handle refund
  const handleRefund = async () => {
    if (!sourceClient || !refundPaiementId || !refundAmount) {
      toast({ variant: "destructive", title: "Erreur", description: "Veuillez remplir tous les champs" });
      return;
    }
    if (loading) return;
    setLoading(true);

    try {
      const blocked = await financialBlockReason(sourceClient);
      if (blocked) throw new Error(blocked);
      const amount = Number(refundAmount);
      const sourcePaiement = sourcePaiements.find(p => p.id === refundPaiementId);

      if (!sourcePaiement) throw new Error("Paiement source non trouvé");
      const availableAmount = Number(sourcePaiement.montant_paye ?? sourcePaiement.montant ?? 0);
      if (!Number.isFinite(amount) || amount <= 0 || amount > availableAmount) {
        throw new Error(`Le remboursement doit être positif et ne pas dépasser le montant payé disponible (${availableAmount.toLocaleString("fr-FR")} F).`);
      }

      // Create refund record
      const { data: refundRecord, error: refundError } = await supabase
        .from('remboursements')
        .insert({
          paiement_id: refundPaiementId,
          client_id: sourceClient.id,
          montant: amount,
          motif: refundNotes,
          mode_remboursement: refundMode,
          numero_compte: refundNumero,
          statut: 'en_attente'
        })
        .select("id")
        .single();

      if (refundError) throw refundError;
      if (!refundRecord?.id) throw new Error("Le remboursement n’a pas été confirmé par la base de données.");

      // Ne jamais confirmer le remboursement si le paiement source n'a pas été mis à jour.
      const { data: updatedPayment, error: updatePaymentError } = await supabase
        .from('paiements')
        .update({
          montant_paye: availableAmount - amount,
          metadata: {
            ...sourcePaiement.metadata,
            remboursement: {
              montant: amount,
              date: new Date().toISOString(),
              notes: refundNotes,
              mode: refundMode
            }
          }
        })
        .eq('id', refundPaiementId)
        .select("id")
        .maybeSingle();

      if (updatePaymentError || !updatedPayment) {
        const { error: rollbackError } = await supabase.from('remboursements').delete().eq("id", refundRecord.id);
        if (rollbackError) {
          throw new Error(`Le paiement source n’a pas été mis à jour (${updatePaymentError?.message || "aucun enregistrement modifié"}). Le remboursement ${refundRecord.id} n’a pas pu être annulé automatiquement (${rollbackError.message}).`);
        }
        throw updatePaymentError || new Error("Le paiement source n’a pas été modifié ; le remboursement incomplet a été annulé.");
      }

      toast({
        title: "Remboursement enregistré",
        description: `${formatMontant(amount)} à rembourser à ${formatStructuredPersonName(sourceClient.nom, sourceClient.prenoms)}`
      });

      setIsRefundDialogOpen(false);
      resetForms();
      queryClient.invalidateQueries({ queryKey: ["gestion-paiements-clients"] });
    } catch (error: any) {
      toast({
        variant: "destructive",
        title: "Erreur",
        description: getSafeErrorMessage(error)
      });
    } finally {
      setLoading(false);
    }
  };

  const resetForms = () => {
    setSourcePhone("");
    setTargetAccount("");
    setTransferAmount("");
    setTransferNotes("");
    setSourceClient(null);
    setTargetClient(null);
    setRefundSourcePhone("");
    setRefundPaiementId("");
    setRefundAmount("");
    setRefundNotes("");
    setRefundMode("Mobile Money");
    setRefundNumero("");
    setSourcePaiements([]);
  };

  return (
    <ProtectedRoute requiredPermission={PERMISSIONS.VIEW_PAIEMENTS}>
      <MainLayout>
        <div className="space-y-6">
          {/* Header */}
          <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
            <div>
              <h1 className="text-2xl md:text-3xl font-bold flex items-center gap-2"><CreditCard className="h-7 w-7 text-primary" />Gestion des Paiements</h1>
              
            </div>
          </div>

          {canFinancialOverview && (
          <>
          <div className="kpi-grid crm-two-col-mobile crm-indicator-grid grid grid-cols-2 sm:grid-cols-2 lg:grid-cols-4 gap-2 sm:gap-4">
            <Card>
              <CardContent className="p-4">
                <div className="flex min-w-0 items-start gap-2 sm:items-center sm:gap-3">
                  <div className="shrink-0 p-2 bg-blue-100 rounded-lg"><TrendingUp className="h-5 w-5 text-blue-600" /></div>
                  <div className="min-w-0 flex-1"><p className="text-xs leading-snug text-muted-foreground">Chiffre d'affaires prévisionnel</p><p className="whitespace-nowrap text-[clamp(0.58rem,2.8vw,0.875rem)] font-bold leading-snug tracking-tight tabular-nums">{formatMontant(stats.caPrevisionnel)}</p></div>
                </div>
              </CardContent>
            </Card>
            <Card>
              <CardContent className="p-4">
                <div className="flex min-w-0 items-start gap-2 sm:items-center sm:gap-3">
                  <div className="shrink-0 p-2 bg-green-100 rounded-lg"><CheckCircle className="h-5 w-5 text-green-600" /></div>
                  <div className="min-w-0 flex-1"><p className="text-xs leading-snug text-muted-foreground">Montant encaissé</p><p className="whitespace-nowrap text-[clamp(0.58rem,2.8vw,0.875rem)] font-bold leading-snug tracking-tight tabular-nums">{formatMontant(stats.montantTotal)}</p></div>
                </div>
              </CardContent>
            </Card>
            <Card>
              <CardContent className="p-4">
                <div className="flex min-w-0 items-start gap-2 sm:items-center sm:gap-3">
                  <div className="shrink-0 p-2 bg-orange-100 rounded-lg"><ArrowUpRight className="h-5 w-5 text-orange-600" /></div>
                  <div className="min-w-0 flex-1"><p className="text-xs leading-snug text-muted-foreground">Montant restant à encaisser</p><p className="whitespace-nowrap text-[clamp(0.58rem,2.8vw,0.875rem)] font-bold leading-snug tracking-tight tabular-nums">{formatMontant(stats.montantRestant)}</p></div>
                </div>
              </CardContent>
            </Card>
            <Card className="bg-amber-50 border-amber-200">
              <CardContent className="p-4">
                <div className="flex min-w-0 items-start gap-2 sm:items-center sm:gap-3">
                  <div className="shrink-0 p-2 bg-amber-100 rounded-lg"><Coins className="h-5 w-5 text-amber-600" /></div>
                  {canViewClientMoney && <div className="min-w-0 flex-1"><p className="text-xs leading-snug text-amber-700">Monnaie client</p><p className="whitespace-nowrap text-[clamp(0.58rem,2.8vw,0.875rem)] font-bold leading-snug tracking-tight tabular-nums text-amber-800">{formatMontant(stats.monnaieDisponible)}</p></div>}
                </div>
              </CardContent>
            </Card>
          </div>
          </>
          )}

          <PaiementsAValider />
          {/* Tabs */}
          <Tabs defaultValue="paiements" className="space-y-4">
            <TabsList className="grid w-full sm:w-auto grid-cols-1 min-[420px]:grid-cols-2 gap-2">
              <TabsTrigger value="paiements" className="gap-2">
                <CreditCard className="h-4 w-4" />
                Paiements
              </TabsTrigger>

              {canManage && <TabsTrigger value="operations" className="gap-2">
                <ArrowRightLeft className="h-4 w-4" />
                Opérations
              </TabsTrigger>}
            </TabsList>

            {/* Vue financière par client : les paiements se lancent depuis la fiche client via KKiaPay. */}
            <TabsContent value="paiements" className="space-y-4">
              <ClientPaymentWorkspace
                onTransfer={canTransferPayment ? (client: any) => {
                  setSourcePhone(client.telephone || "");
                  setTargetAccount("");
                  setTransferAmount("");
                  setTransferNotes("");
                  void searchClient(client.telephone || "", "source");
                  setIsTransferDialogOpen(true);
                } : undefined}
                onRefund={canRefundPayment ? (client: any) => {
                  setRefundSourcePhone(client.telephone || "");
                  setRefundPaiementId("");
                  setRefundAmount("");
                  setRefundNotes("");
                  setRefundMode("Mobile Money");
                  void searchClient(client.telephone || "", "source");
                  setIsRefundDialogOpen(true);
                } : undefined}
                onConvertMoney={canManageClientMoneyActions ? (client: any) => {
                  setMoneyConversionClient(client);
                  setMoneyConversionDays("1");
                } : undefined}
              />
            </TabsContent>

            {/* Monnaie client conservée dans les indicateurs; aucune conversion tarifaire artificielle. */}

            {/* Operations Tab */}
            {canManage && <TabsContent value="operations" className="space-y-4">
              <div className="grid md:grid-cols-2 gap-4">
                {canTransferPayment && <Card className="hover:shadow-lg transition-shadow cursor-pointer" onClick={() => setIsTransferDialogOpen(true)}>
                  <CardContent className="p-6 text-center">
                    <div className="inline-flex items-center justify-center w-16 h-16 bg-blue-100 rounded-full mb-4">
                      <ArrowRightLeft className="h-8 w-8 text-blue-600" />
                    </div>
                    <h3 className="font-semibold text-lg">Transfert</h3>
                    
                  </CardContent>
                </Card>}

                {canRefundPayment && <Card className="hover:shadow-lg transition-shadow cursor-pointer" onClick={() => setIsRefundDialogOpen(true)}>
                  <CardContent className="p-6 text-center">
                    <div className="inline-flex items-center justify-center w-16 h-16 bg-red-100 rounded-full mb-4">
                      <ArrowDownLeft className="h-8 w-8 text-red-600" />
                    </div>
                    <h3 className="font-semibold text-lg">Remboursement</h3>
                    
                  </CardContent>
                </Card>}
              </div>
            </TabsContent>}
          </Tabs>

          <Dialog open={Boolean(moneyConversionClient)} onOpenChange={(open) => { if (!open) { setMoneyConversionClient(null); setMoneyConversionDays("1"); } }}>
            <DialogContent className="max-w-sm">
              <DialogHeader>
                <DialogTitle className="flex items-center gap-2"><Coins className="h-5 w-5 text-amber-600" />Convertir la monnaie en jours</DialogTitle>
                <DialogDescription>{formatStructuredPersonName(moneyConversionClient?.nom, moneyConversionClient?.prenoms)}</DialogDescription>
              </DialogHeader>
              <div className="space-y-3">
                <p className="text-sm text-muted-foreground">Monnaie disponible : <strong>{formatMontant(Number(moneyConversionClient?.monnaie_client || 0))} F CFA</strong></p>
                <div className="space-y-2">
                  <Label>Nombre de jours à convertir</Label>
                  <Input type="number" min="1" step="1" inputMode="numeric" value={moneyConversionDays} onChange={(event) => setMoneyConversionDays(event.target.value)} />
                </div>
              </div>
              <DialogFooter>
                <Button type="button" variant="outline" onClick={() => setMoneyConversionClient(null)}>Annuler</Button>
                <Button type="button" onClick={() => void handleConvertMoneyToDays()} disabled={moneyConversionLoading || !moneyConversionClient || Number(moneyConversionDays) <= 0}>
                  {moneyConversionLoading ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <Coins className="mr-2 h-4 w-4" />}
                  Convertir en jours
                </Button>
              </DialogFooter>
            </DialogContent>
          </Dialog>

          {/* Transfer Dialog */}
          <Dialog open={isTransferDialogOpen} onOpenChange={(open) => { setIsTransferDialogOpen(open); if (!open) resetForms(); }}>
            <DialogContent className="max-w-lg">
              <DialogHeader>
                <DialogTitle className="flex items-center gap-2">
                  <ArrowRightLeft className="h-5 w-5 text-blue-600" />
                  Transférer un paiement
                </DialogTitle>
                
              </DialogHeader>
              <div className="space-y-4">
                {/* Source - Débiteur */}
                <div className="space-y-2">
                  <Label>Numéro téléphone du débiteur (source)</Label>
                  <CountryPhoneInput
                    label=""
                    countryCode="+225"
                    localValue={sourcePhone}
                    onChange={(v) => {
                      setSourcePhone(v.internationalValue);
                      searchClient(v.internationalValue, "source");
                    }}
                  />
                  {sourceClient && (
                    <div className="bg-green-50 p-2 rounded border border-green-200">
                      <p className="text-sm font-medium text-green-800">✓ {formatStructuredPersonName(sourceClient.nom, sourceClient.prenoms)}</p>
                      <p className="text-xs text-green-600">ID client : {sourceClient.id_unique}</p>
                    </div>
                  )}
                </div>

                {/* Destination - Bénéficiaire */}
                <div className="space-y-2">
                  <Label>Numéro de compte du bénéficiaire (destination)</Label>
                  <Input
                    type="text"
                    placeholder="Ex: AC-2025-000123 ou téléphone"
                    value={targetAccount}
                    onChange={(e) => {
                      setTargetAccount(e.target.value);
                      searchClient(e.target.value, 'target');
                    }}
                  />
                  {targetClient && (
                    <div className="bg-blue-50 p-2 rounded border border-blue-200">
                      <p className="text-sm font-medium text-blue-800">✓ {formatStructuredPersonName(targetClient.nom, targetClient.prenoms)}</p>
                      <p className="text-xs text-blue-600">ID client : {targetClient.id_unique}</p>
                    </div>
                  )}
                </div>

                <div className="space-y-2">
                  <Label>Montant à transférer (F CFA)</Label>
                  <Input
                    type="number"
                    placeholder="Montant"
                    value={transferAmount}
                    onChange={(e) => setTransferAmount(e.target.value)}
                  />
                </div>
                <div className="space-y-2">
                  <Label>Motif du transfert (optionnel)</Label>
                  <Textarea
                    placeholder="Raison du transfert"
                    value={transferNotes}
                    onChange={(e) => setTransferNotes(e.target.value)}
                  />
                </div>
              </div>
              <DialogFooter>
                <Button variant="outline" onClick={() => setIsTransferDialogOpen(false)}>Annuler</Button>
                <Button onClick={handleTransfer} disabled={loading || !sourceClient || !targetClient || !transferAmount}>
                  {loading ? <Loader2 className="h-4 w-4 animate-spin mr-2" /> : <ArrowRightLeft className="h-4 w-4 mr-2" />}
                  Transférer
                </Button>
              </DialogFooter>
            </DialogContent>
          </Dialog>

          {/* Refund Dialog */}
          <Dialog open={isRefundDialogOpen} onOpenChange={(open) => { setIsRefundDialogOpen(open); if (!open) resetForms(); }}>
            <DialogContent className="max-w-lg">
              <DialogHeader>
                <DialogTitle className="flex items-center gap-2">
                  <ArrowDownLeft className="h-5 w-5 text-red-600" />
                  Effectuer un remboursement
                </DialogTitle>
                
              </DialogHeader>
              <div className="space-y-4">
                {/* Source - Client */}
                <div className="space-y-2">
                  <Label>Numéro téléphone du client</Label>
                  <CountryPhoneInput
                    label=""
                    countryCode="+225"
                    localValue={refundSourcePhone}
                    onChange={(v) => {
                      setRefundSourcePhone(v.internationalValue);
                      searchClient(v.internationalValue, "source");
                    }}
                  />
                  {sourceClient && (
                    <div className="bg-muted p-2 rounded">
                      <p className="text-sm font-medium">✓ {formatStructuredPersonName(sourceClient.nom, sourceClient.prenoms)}</p>
                    </div>
                  )}
                </div>

                {/* Sélection du paiement source */}
                {sourcePaiements.length > 0 && (
                  <div className="space-y-2">
                    <Label>Paiement source à rembourser</Label>
                    <Select value={refundPaiementId} onValueChange={setRefundPaiementId}>
                      <SelectTrigger>
                        <SelectValue placeholder="Sélectionner le paiement" />
                      </SelectTrigger>
                      <SelectContent>
                        {sourcePaiements.map((p) => (
                          <SelectItem key={p.id} value={p.id}>
                            {p.reference} - {formatMontant(p.montant_paye || p.montant)} ({new Date(p.date_paiement || p.created_at).toLocaleDateString('fr-FR')})
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </div>
                )}

                <div className="space-y-2">
                  <Label>Montant à rembourser (F CFA)</Label>
                  <Input
                    type="number"
                    placeholder="Montant"
                    value={refundAmount}
                    onChange={(e) => setRefundAmount(e.target.value)}
                  />
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                  <div className="space-y-2">
                    <Label>Mode de remboursement</Label>
                    <Select value={refundMode} onValueChange={setRefundMode}>
                      <SelectTrigger>
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="Mobile Money">Mobile Money</SelectItem>
                        <SelectItem value="Orange Money">Orange Money</SelectItem>
                        <SelectItem value="Virement">Virement bancaire</SelectItem>
                        <SelectItem value="Espèces">Espèces</SelectItem>
                      </SelectContent>
                    </Select>
                  </div>
                  <div className="space-y-2">
                    <Label>Numéro de compte</Label>
                    <Input
                      placeholder="Numéro du compte"
                      value={refundNumero}
                      onChange={(e) => setRefundNumero(e.target.value)}
                    />
                  </div>
                </div>

                <div className="space-y-2">
                  <Label>Motif du remboursement</Label>
                  <Textarea
                    placeholder="Raison du remboursement"
                    value={refundNotes}
                    onChange={(e) => setRefundNotes(e.target.value)}
                  />
                </div>

                <div className="bg-yellow-50 p-3 rounded-lg flex items-start gap-2">
                  <AlertTriangle className="h-5 w-5 text-yellow-600 flex-shrink-0" />
                  
                </div>
              </div>
              <DialogFooter>
                <Button variant="outline" onClick={() => setIsRefundDialogOpen(false)}>Annuler</Button>
                <Button variant="destructive" onClick={handleRefund} disabled={loading || !sourceClient || !refundPaiementId || !refundAmount}>
                  {loading ? <Loader2 className="h-4 w-4 animate-spin mr-2" /> : <ArrowDownLeft className="h-4 w-4 mr-2" />}
                  Rembourser
                </Button>
              </DialogFooter>
            </DialogContent>
          </Dialog>

        </div>
      </MainLayout>
    </ProtectedRoute>
  );
};

export default GestionPaiements;
