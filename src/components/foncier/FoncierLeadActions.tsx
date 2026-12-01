import { useState, type FormEvent } from "react";
import { Plus, UserPlus } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { CountryPhoneInput } from "@/components/common/CountryPhoneInput";
import { GeographieCascade } from "@/components/common/GeographieCascade";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import { useToast } from "@/hooks/use-toast";

const FONCIER_ROLES = new Set([
  "mobilisateur_foncier",
  "superviseur_mobilisation_fonciere",
  "responsable_foncier",
]);

const emptyLead = {
  nom: "",
  prenoms: "",
  telephone: "",
  telephone_indicatif: "",
  telephone_local: "",
  email: "",
  district_id: "",
  region_id: "",
  departement_id: "",
  sous_prefecture_id: "",
  village_id: "",
  localite: "",
  superficie_disponible_ha: "",
  commentaire: "",
};

const emptyReferral = {
  nom: "",
  prenoms: "",
  telephone: "",
  telephone_indicatif: "",
  telephone_local: "",
  email: "",
  district_id: "",
  region_id: "",
  departement_id: "",
  sous_prefecture_id: "",
  village_id: "",
  village: "",
  notes: "",
};

const FoncierLeadActions = () => {
  const { user, userRoles } = useAuth();
  const { can } = usePermissions();
  const { toast } = useToast();
  const isFoncierUser = userRoles.some((role) => FONCIER_ROLES.has(String(role).trim().toLowerCase()))
    && !userRoles.some((role) => ["pdg", "dg"].includes(String(role).trim().toLowerCase()));
  const canCreateLead = isFoncierUser && can("leads.create");
  const canRecommend = isFoncierUser && can("foncier.mobilizer_referrals.create");

  const [leadOpen, setLeadOpen] = useState(false);
  const [referralOpen, setReferralOpen] = useState(false);
  const [savingLead, setSavingLead] = useState(false);
  const [savingReferral, setSavingReferral] = useState(false);
  const [lead, setLead] = useState<any>({ ...emptyLead });
  const [referral, setReferral] = useState<any>({ ...emptyReferral });

  const updateLeadGeo = (geo: any) => setLead((current: any) => ({
    ...current,
    district_id: geo.districtId || "",
    region_id: geo.regionId || "",
    departement_id: geo.departementId || "",
    sous_prefecture_id: geo.sousPrefectureId || "",
    village_id: geo.villageId || "",
    localite: geo.villageName || current.localite,
    region_residence: geo.regionName || current.region_residence,
  }));

  const updateReferralGeo = (geo: any) => setReferral((current: any) => ({
    ...current,
    district_id: geo.districtId || "",
    region_id: geo.regionId || "",
    departement_id: geo.departementId || "",
    sous_prefecture_id: geo.sousPrefectureId || "",
    village_id: geo.villageId || "",
    village: geo.villageName || current.village,
  }));

  const validateIdentityAndGeo = (values: any) => {
    if (!String(values.nom || "").trim() || !String(values.prenoms || "").trim()) {
      toast({ variant: "destructive", title: "Identité incomplète", description: "Renseignez le nom et les prénoms." });
      return false;
    }
    if (!String(values.telephone || "").trim()) {
      toast({ variant: "destructive", title: "Téléphone obligatoire", description: "Renseignez un numéro de téléphone joignable." });
      return false;
    }
    if (!values.district_id || !values.region_id || !values.departement_id) {
      toast({ variant: "destructive", title: "Localisation incomplète", description: "Sélectionnez le district, la région et le département concernés." });
      return false;
    }
    return true;
  };

  const saveLead = async (event: FormEvent) => {
    event.preventDefault();
    if (!user?.id || !canCreateLead) return;
    if (!validateIdentityAndGeo(lead)) return;
    setSavingLead(true);
    try {
      const { error } = await (supabase as any).from("leads").insert({
        nom: String(lead.nom).trim().toLocaleUpperCase("fr-FR"),
        prenoms: String(lead.prenoms).trim().toLocaleUpperCase("fr-FR"),
        nom_complet: [lead.prenoms, lead.nom].filter(Boolean).join(" ").trim(),
        telephone: lead.telephone,
        email: String(lead.email || "").trim() || null,
        type_lead: "proprietaire_foncier",
        type_personne: "personne_physique",
        etape_pipeline: "lead",
        statut: "nouveau",
        source: "commercial_terrain",
        dispose_terrain: true,
        superficie_disponible_ha: lead.superficie_disponible_ha ? Number(lead.superficie_disponible_ha) : null,
        district_id: lead.district_id,
        region_id: lead.region_id,
        departement_id: lead.departement_id,
        sous_prefecture_id: lead.sous_prefecture_id || null,
        village_id: lead.village_id || null,
        localite: lead.localite || null,
        region_residence: lead.region_residence || null,
        commentaire: String(lead.commentaire || "").trim() || null,
        offre_code: null,
        formule_code: null,
        assigned_to: user.id,
        created_by: user.id,
      });
      if (error) throw error;
      toast({ title: "Lead foncier enregistré", description: "Le contact est rattaché à votre portefeuille foncier." });
      setLead({ ...emptyLead });
      setLeadOpen(false);
    } catch (error: any) {
      toast({ variant: "destructive", title: "Enregistrement impossible", description: error?.message || "Le lead foncier n'a pas pu être enregistré." });
    } finally {
      setSavingLead(false);
    }
  };

  const saveReferral = async (event: FormEvent) => {
    event.preventDefault();
    if (!user?.id || !canRecommend) return;
    if (!validateIdentityAndGeo(referral)) return;
    setSavingReferral(true);
    try {
      const { error } = await (supabase as any).from("foncier_mobilizer_referrals").insert({
        nom: String(referral.nom).trim().toLocaleUpperCase("fr-FR"),
        prenoms: String(referral.prenoms).trim().toLocaleUpperCase("fr-FR"),
        telephone: referral.telephone,
        email: String(referral.email || "").trim() || null,
        district_id: referral.district_id,
        region_id: referral.region_id,
        departement_id: referral.departement_id,
        sous_prefecture_id: referral.sous_prefecture_id || null,
        village: referral.village || null,
        notes: String(referral.notes || "").trim() || null,
        recommended_by: user.id,
        updated_by: user.id,
      });
      if (error) throw error;
      toast({ title: "Recommandation enregistrée", description: "Le filleul mobilisateur a été transmis pour prise de contact." });
      setReferral({ ...emptyReferral });
      setReferralOpen(false);
    } catch (error: any) {
      toast({ variant: "destructive", title: "Recommandation impossible", description: error?.message || "La recommandation n'a pas pu être enregistrée." });
    } finally {
      setSavingReferral(false);
    }
  };

  if (!canCreateLead && !canRecommend) return null;

  return (
    <div className="flex flex-wrap items-center gap-2">
      {canCreateLead && (
        <Button type="button" variant="outline" onClick={() => setLeadOpen(true)}>
          <Plus className="mr-2 h-4 w-4" />Nouveau lead foncier
        </Button>
      )}
      {canRecommend && (
        <Button type="button" variant="outline" onClick={() => setReferralOpen(true)}>
          <UserPlus className="mr-2 h-4 w-4" />Filleul mobilisateur
        </Button>
      )}

      <Dialog open={leadOpen} onOpenChange={setLeadOpen}>
        <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl">
          <DialogHeader><DialogTitle>Nouveau lead foncier</DialogTitle></DialogHeader>
          <form className="space-y-4" onSubmit={saveLead}>
            <div className="grid gap-3 sm:grid-cols-2">
              <div className="space-y-1"><Label>Nom du propriétaire / représentant *</Label><Input required value={lead.nom} onChange={(event) => setLead((current: any) => ({ ...current, nom: event.target.value }))} /></div>
              <div className="space-y-1"><Label>Prénoms *</Label><Input required value={lead.prenoms} onChange={(event) => setLead((current: any) => ({ ...current, prenoms: event.target.value }))} /></div>
              <div className="space-y-1 sm:col-span-2"><CountryPhoneInput label="Téléphone principal *" required countryCode={lead.telephone_indicatif || undefined} localValue={lead.telephone_local || lead.telephone || ""} onChange={(value: any) => setLead((current: any) => ({ ...current, telephone_indicatif: value.callingCode, telephone_local: value.localValue, telephone: value.internationalValue }))} /></div>
              <div className="space-y-1 sm:col-span-2"><Label>Email</Label><Input type="email" value={lead.email} onChange={(event) => setLead((current: any) => ({ ...current, email: event.target.value }))} /></div>
            </div>
            <div className="space-y-2">
              <Label>Localisation du terrain *</Label>
              <GeographieCascade districtId={lead.district_id} regionId={lead.region_id} departementId={lead.departement_id} sousPrefectureId={lead.sous_prefecture_id} villageId={lead.village_id} required onChange={updateLeadGeo} />
            </div>
            <div className="grid gap-3 sm:grid-cols-2">
              <div className="space-y-1"><Label>Superficie disponible (ha)</Label><Input type="number" min="0" step="0.01" value={lead.superficie_disponible_ha} onChange={(event) => setLead((current: any) => ({ ...current, superficie_disponible_ha: event.target.value }))} /></div>
              <div className="space-y-1"><Label>Informations utiles</Label><Textarea rows={2} value={lead.commentaire} onChange={(event) => setLead((current: any) => ({ ...current, commentaire: event.target.value }))} /></div>
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setLeadOpen(false)} disabled={savingLead}>Annuler</Button>
              <Button type="submit" disabled={savingLead}>{savingLead ? "Enregistrement…" : "Enregistrer le lead foncier"}</Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      <Dialog open={referralOpen} onOpenChange={setReferralOpen}>
        <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-2xl">
          <DialogHeader><DialogTitle>Recommander un filleul mobilisateur foncier</DialogTitle></DialogHeader>
          <form className="space-y-4" onSubmit={saveReferral}>
            <div className="grid gap-3 sm:grid-cols-2">
              <div className="space-y-1"><Label>Nom *</Label><Input required value={referral.nom} onChange={(event) => setReferral((current: any) => ({ ...current, nom: event.target.value }))} /></div>
              <div className="space-y-1"><Label>Prénoms *</Label><Input required value={referral.prenoms} onChange={(event) => setReferral((current: any) => ({ ...current, prenoms: event.target.value }))} /></div>
              <div className="space-y-1 sm:col-span-2"><CountryPhoneInput label="Téléphone *" required countryCode={referral.telephone_indicatif || undefined} localValue={referral.telephone_local || referral.telephone || ""} onChange={(value: any) => setReferral((current: any) => ({ ...current, telephone_indicatif: value.callingCode, telephone_local: value.localValue, telephone: value.internationalValue }))} /></div>
              <div className="space-y-1 sm:col-span-2"><Label>Email</Label><Input type="email" value={referral.email} onChange={(event) => setReferral((current: any) => ({ ...current, email: event.target.value }))} /></div>
            </div>
            <div className="space-y-2">
              <Label>Zone de mobilisation proposée *</Label>
              <GeographieCascade districtId={referral.district_id} regionId={referral.region_id} departementId={referral.departement_id} sousPrefectureId={referral.sous_prefecture_id} villageId={referral.village_id} required onChange={updateReferralGeo} />
            </div>
            <div className="space-y-1"><Label>Commentaire</Label><Textarea rows={2} value={referral.notes} onChange={(event) => setReferral((current: any) => ({ ...current, notes: event.target.value }))} /></div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setReferralOpen(false)} disabled={savingReferral}>Annuler</Button>
              <Button type="submit" disabled={savingReferral}>{savingReferral ? "Enregistrement…" : "Enregistrer la recommandation"}</Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default FoncierLeadActions;
