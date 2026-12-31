import { useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import GeographieCascade from "@/components/common/GeographieCascade";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import { useToast } from "@/hooks/use-toast";
import { Loader2, MapPinned } from "lucide-react";

const blank = { districtId: "", regionId: "", departementId: "", sousPrefectureId: "", villageId: "", villageName: "", regionName: "" };
type Props = { open: boolean; onOpenChange: (value: boolean) => void; userId: string; onCreated?: () => void };

export default function FoncierLeadDialog({ open, onOpenChange, userId, onCreated }: Props) {
  const { toast } = useToast();
  const [saving, setSaving] = useState(false);
  const [nom, setNom] = useState(""); const [prenoms, setPrenoms] = useState("");
  const [telephone, setTelephone] = useState(""); const [code, setCode] = useState("+225"); const [localPhone, setLocalPhone] = useState("");
  const [whatsapp, setWhatsapp] = useState(""); const [whatsappCode, setWhatsappCode] = useState("+225"); const [whatsappLocal, setWhatsappLocal] = useState("");
  const [email, setEmail] = useState(""); const [localite, setLocalite] = useState("");
  const [surface, setSurface] = useState(""); const [surfaceAgri, setSurfaceAgri] = useState(""); const [note, setNote] = useState("");
  const [geo, setGeo] = useState<any>(blank);
  const reset = () => { setNom(""); setPrenoms(""); setTelephone(""); setCode("+225"); setLocalPhone(""); setWhatsapp(""); setWhatsappCode("+225"); setWhatsappLocal(""); setEmail(""); setLocalite(""); setSurface(""); setSurfaceAgri(""); setNote(""); setGeo(blank); };

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!nom.trim() || !prenoms.trim() || !telephone.trim()) return toast({ variant: "destructive", title: "Informations manquantes", description: "Nom, prénom et téléphone sont obligatoires." });
    if (!geo.districtId || !geo.regionId || !geo.departementId) return toast({ variant: "destructive", title: "Localisation obligatoire", description: "Sélectionnez le district, la région et le département de votre périmètre." });
    if (!surface || Number(surface) <= 0) return toast({ variant: "destructive", title: "Superficie obligatoire", description: "Indiquez la superficie disponible en hectares." });
    setSaving(true);
    try {
      const { error } = await (supabase as any).from("leads").insert({
        nom: nom.trim().toUpperCase(), prenoms: prenoms.trim().toUpperCase(), nom_complet: `${prenoms.trim()} ${nom.trim()}`,
        telephone, whatsapp: whatsapp.trim() || null, whatsapp_indicatif: whatsappCode, whatsapp_local: whatsappLocal || null, email: email.trim() || null,
        district_id: geo.districtId, region_id: geo.regionId, departement_id: geo.departementId,
        sous_prefecture_id: geo.sousPrefectureId || null, village_id: geo.villageId || null,
        localite: localite.trim() || geo.villageName || null, lieu_residence: localite.trim() || geo.villageName || null, region_residence: geo.regionName || null,
        type_personne: "personne_physique", type_lead: "proprietaire_foncier", etape_pipeline: "lead", etape_conversion: "lead",
        statut: "nouveau", source: "recommandation", dispose_terrain: true, superficie_disponible_ha: Number(surface),
        superficie_a_valoriser_ha: surfaceAgri ? Number(surfaceAgri) : null, est_diaspora: false, created_by: userId, assigned_to: userId, commentaire: note.trim() || null,
      });
      if (error) throw error;
      toast({ title: "Contact foncier enregistré" }); reset(); onOpenChange(false); onCreated?.();
    } catch (err: any) {
      toast({ variant: "destructive", title: "Enregistrement impossible", description: err?.code === "42501" ? "La localisation ne correspond pas à votre périmètre attribué." : err?.message || "Erreur d'enregistrement." });
    } finally { setSaving(false); }
  };

  return <Dialog open={open} onOpenChange={(v) => { if (!v && !saving) reset(); onOpenChange(v); }}>
    <DialogContent className="max-h-[92dvh] max-w-2xl overflow-y-auto">
      <DialogHeader><DialogTitle className="flex items-center gap-2"><MapPinned className="h-5 w-5" />Nouveau contact foncier</DialogTitle></DialogHeader>
      <form onSubmit={submit} className="space-y-4">
        <div className="grid gap-3 sm:grid-cols-2">
          <div><Label>Nom *</Label><Input value={nom} onChange={(e) => setNom(e.target.value)} required /></div>
          <div><Label>Prénom(s) *</Label><Input value={prenoms} onChange={(e) => setPrenoms(e.target.value)} required /></div>
          <div><CountryPhoneInput label="Téléphone principal" required countryCode={code} localValue={localPhone} onChange={(v) => { setCode(v.callingCode); setLocalPhone(v.localValue); setTelephone(v.internationalValue); }} /></div>
          <div><CountryPhoneInput label="WhatsApp (facultatif)" countryCode={whatsappCode} localValue={whatsappLocal} onChange={(v) => { setWhatsappCode(v.callingCode); setWhatsappLocal(v.localValue); setWhatsapp(v.internationalValue); }} /></div>
          <div className="sm:col-span-2"><Label>E-mail (facultatif)</Label><Input type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
        </div>
        <div className="space-y-2 rounded-lg border p-3"><Label>Localisation du terrain *</Label>
          <GeographieCascade districtId={geo.districtId} regionId={geo.regionId} departementId={geo.departementId} sousPrefectureId={geo.sousPrefectureId} villageId={geo.villageId} required showVillage onChange={(g) => setGeo((v: any) => ({ ...v, ...g, districtId: g.districtId || "", regionId: g.regionId || "", departementId: g.departementId || "", sousPrefectureId: g.sousPrefectureId || "", villageId: g.villageId || "" }))} />
          <Label>Village / localité précisée</Label><Input value={localite} onChange={(e) => setLocalite(e.target.value)} />
        </div>
        <div className="grid gap-3 sm:grid-cols-2"><div><Label>Superficie disponible (ha) *</Label><Input type="number" min="0.01" step="0.01" value={surface} onChange={(e) => setSurface(e.target.value)} required /></div><div><Label>Superficie à valoriser (ha)</Label><Input type="number" min="0" step="0.01" value={surfaceAgri} onChange={(e) => setSurfaceAgri(e.target.value)} /></div></div>
        <div><Label>Observation (facultatif)</Label><Textarea value={note} onChange={(e) => setNote(e.target.value)} rows={2} /></div>
        <div className="flex justify-end gap-2"><Button type="button" variant="outline" onClick={() => onOpenChange(false)} disabled={saving}>Annuler</Button><Button type="submit" disabled={saving}>{saving ? <><Loader2 className="mr-2 h-4 w-4 animate-spin" />Enregistrement…</> : "Enregistrer le contact foncier"}</Button></div>
      </form>
    </DialogContent>
  </Dialog>;
}
