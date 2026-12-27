import { useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { useToast } from "@/hooks/use-toast";
import { Loader2, UserRoundPlus } from "lucide-react";

type Props = { open: boolean; onOpenChange: (value: boolean) => void; userId: string };
export default function FoncierMobilizerReferralDialog({ open, onOpenChange, userId }: Props) {
  const { toast } = useToast();
  const [saving, setSaving] = useState(false);
  const [nom, setNom] = useState(""); const [telephone, setTelephone] = useState("");
  const [email, setEmail] = useState(""); const [localite, setLocalite] = useState("");
  const [experience, setExperience] = useState(""); const [commentaire, setCommentaire] = useState("");
  const reset = () => { setNom(""); setTelephone(""); setEmail(""); setLocalite(""); setExperience(""); setCommentaire(""); };
  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!nom.trim() || !telephone.trim()) return toast({ variant: "destructive", title: "Informations manquantes", description: "Le nom et le téléphone du candidat sont obligatoires." });
    setSaving(true);
    try {
      const { error } = await (supabase as any).from("foncier_mobilizer_referrals").insert({
        nom_complet: nom.trim(), telephone: telephone.trim(), email: email.trim() || null,
        localite: localite.trim() || null, experience: experience.trim() || null,
        commentaire: commentaire.trim() || null, referred_by: userId,
      });
      if (error) throw error;
      toast({ title: "Recommandation enregistrée", description: "Le candidat est transmis à l’équipe foncière pour examen." });
      reset(); onOpenChange(false);
    } catch (err: any) {
      toast({ variant: "destructive", title: "Recommandation impossible", description: err?.message || "La recommandation n'a pas pu être enregistrée." });
    } finally { setSaving(false); }
  };
  return <Dialog open={open} onOpenChange={(v) => { if (!v && !saving) reset(); onOpenChange(v); }}>
    <DialogContent className="max-w-lg">
      <DialogHeader><DialogTitle className="flex items-center gap-2"><UserRoundPlus className="h-5 w-5" />Recommander un mobilisateur foncier</DialogTitle></DialogHeader>
      <form onSubmit={submit} className="space-y-3">
        <div><Label>Nom et prénoms du candidat *</Label><Input value={nom} onChange={(e) => setNom(e.target.value)} required /></div>
        <div><Label>Téléphone *</Label><Input value={telephone} onChange={(e) => setTelephone(e.target.value)} required placeholder="+225…" /></div>
        <div><Label>E-mail (facultatif)</Label><Input type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
        <div><Label>Localité / zone de résidence</Label><Input value={localite} onChange={(e) => setLocalite(e.target.value)} /></div>
        <div><Label>Expérience de mobilisation</Label><Input value={experience} onChange={(e) => setExperience(e.target.value)} /></div>
        <div><Label>Motif de la recommandation</Label><Textarea value={commentaire} onChange={(e) => setCommentaire(e.target.value)} rows={2} /></div>
        <div className="flex justify-end gap-2"><Button type="button" variant="outline" onClick={() => onOpenChange(false)} disabled={saving}>Annuler</Button><Button type="submit" disabled={saving}>{saving ? <><Loader2 className="mr-2 h-4 w-4 animate-spin" />Envoi…</> : "Transmettre la recommandation"}</Button></div>
      </form>
    </DialogContent>
  </Dialog>;
}
