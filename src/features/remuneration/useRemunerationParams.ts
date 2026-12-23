import { useEffect, useState } from "react";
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

export function useRemunerationParams() {
  const [params, setParams] = useState<RemunerationParams>(DEFAULT_PARAMS);
  const [loading, setLoading] = useState(true);
  useEffect(() => {
    let live = true;
    const load = () => fetchRows().then((rows) => live && setParams(rowsToParams(rows))).catch(() => undefined);
    load().finally(() => live && setLoading(false));
    const channel = supabase
      .channel("public-remuneration-params")
      .on("postgres_changes", { event: "*", schema: "public", table: "grille_remuneration" }, () => { void load(); })
      .on("postgres_changes", { event: "*", schema: "public", table: "offres" }, () => { void load(); })
      .subscribe();
    return () => { live = false; void supabase.removeChannel(channel); };
  }, []);
  return { params, loading };
}
