import { useEffect, useMemo, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { DEFAULT_PARAMS } from "./defaults";
import { rowsToParams, type RegleRow } from "./mapRows";
import type { RemunerationParams } from "./types";

/** Barèmes publics : v_public_remuneration (lecture seule), rafraîchis en direct. */
async function fetchRows(): Promise<RegleRow[]> {
  const { data, error } = await (supabase as any)
    .from("v_public_remuneration")
    .select("code_regle,montant,taux_pourcentage,annee_application,actif");
  if (error) throw error;
  return (data || []) as RegleRow[];
}

export interface PromotionActive { nom: string; pourcentage: number; dateFin: string | null }
export interface PublicOfferPrice { id:string; code:string; nom:string; famille_offre:string|null; montant_total_par_ha:number|null; montant_pi_par_ha:number|null; montant_cash_par_ha:number|null; mensualite_par_ha:number|null; duree_paiement_mois:number|null; formules_prix:any[] }

/** Promotion en cours (lecture publique) : réduit les POURCENTAGES de commission, jamais le fixe par hectare. */
async function fetchPromotion(): Promise<PromotionActive | null> {
  const today = new Date().toISOString().slice(0, 10);
  const { data } = await (supabase as any)
    .from("promotions")
    .select("nom,pourcentage_reduction,date_debut,date_fin")
    .eq("active", true)
    .order("pourcentage_reduction", { ascending: false })
    .limit(10);
  const current = ((data || []) as any[]).find((row) => (!row.date_debut || String(row.date_debut).slice(0, 10) <= today) && (!row.date_fin || String(row.date_fin).slice(0, 10) >= today) && Number(row.pourcentage_reduction) > 0);
  return current ? { nom: String(current.nom || "Promotion"), pourcentage: Number(current.pourcentage_reduction), dateFin: current.date_fin ? String(current.date_fin).slice(0, 10) : null } : null;
}

export function applyPromotion(params: RemunerationParams, promo: PromotionActive | null): RemunerationParams {
  if (!promo) return params;
  const f = Math.max(0, 1 - promo.pourcentage / 100);
  return {
    ...params,
    commissionComptantHa: { palminvest: params.commissionComptantHa.palminvest * f, terrapalm: params.commissionComptantHa.terrapalm * f },
    commissionRecouvrementMensuelleHa: { palminvest: params.commissionRecouvrementMensuelleHa.palminvest * f, terrapalm: params.commissionRecouvrementMensuelleHa.terrapalm * f },
    tauxComptant: params.tauxComptant * f,
    tauxRecouvrement: params.tauxRecouvrement * f,
    tauxRecouvrementTerroir: params.tauxRecouvrementTerroir * f,
  };
}

async function fetchOfferPrices(): Promise<PublicOfferPrice[]> {
  const { data, error } = await (supabase as any).from("v_public_offre_prix").select("*").order("nom", { ascending: true });
  if (error) throw error;
  return (data || []) as PublicOfferPrice[];
}

export function useRemunerationParams() {
  const [baseParams, setParams] = useState<RemunerationParams>(DEFAULT_PARAMS);
  const [promotion, setPromotion] = useState<PromotionActive | null>(null);
  const [offerPrices, setOfferPrices] = useState<PublicOfferPrice[]>([]);
  const [loading, setLoading] = useState(true);
  useEffect(() => {
    let live = true;
    const load = () => Promise.all([
      fetchRows().then((rows) => live && setParams(rowsToParams(rows))).catch(() => undefined),
      fetchPromotion().then((promo) => live && setPromotion(promo)).catch(() => undefined),
      fetchOfferPrices().then((offers) => live && setOfferPrices(offers)).catch(() => undefined),
    ]);
    load().finally(() => live && setLoading(false));
    const channel = supabase
      .channel("public-remuneration-params")
      .on("postgres_changes", { event: "*", schema: "public", table: "grille_remuneration" }, () => { void load(); })
      .on("postgres_changes", { event: "*", schema: "public", table: "offres" }, () => { void load(); })
      .on("postgres_changes", { event: "*", schema: "public", table: "promotions" }, () => { void load(); })
      .subscribe();
    return () => { live = false; void supabase.removeChannel(channel); };
  }, []);
  const params = useMemo(() => applyPromotion(baseParams, promotion), [baseParams, promotion]);
  return { params, loading, promotion, offerPrices };
}
