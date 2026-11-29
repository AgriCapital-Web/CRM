import { useEffect, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { MapPin, Loader2 } from "lucide-react";
import { formatRecipientName } from "@/lib/utils";
import InteractiveMap from "@/components/maps/InteractiveMap";

interface PlantationMarkerMember {
  id: string;
  lat: number;
  lng: number;
  label: string;
  info: string;
  color?: string;
}
interface PlantationMarker {
  id: string;
  lat: number;
  lng: number;
  label: string;
  info: string;
  color?: string;
  members?: PlantationMarkerMember[];
}
interface SourceLocation {
  id: string;
  label: string;
  url: string | null;
  note: string;
}

export const PlantationsMap = () => {
  const [markers, setMarkers] = useState<PlantationMarker[]>([]);
  const [sourceLocations, setSourceLocations] = useState<SourceLocation[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let active = true;
    const fetchPlantations = async () => {
      const num = (...values: any[]) => {
        for (const v of values) {
          if (v === null || v === undefined || v === "") continue;
          const n = Number(v);
          if (Number.isFinite(n)) return n;
        }
        return NaN;
      };
      try {
        const [plantRes, clientRes, parcelRes, campementRes, villageRes, ownerRes] = await Promise.all([
          (supabase as any).from("plantations")
            .select("id,id_unique,nom_plantation,latitude,longitude,localisation_gps_lat,localisation_gps_lng,localisation_source_url,localisation_reference_plantation_id,localisation_distance_m,superficie_ha,surface_reellement_plantee,village_nom,village,localite,parcelle_id,client_id,statut,statut_global,alerte_non_paiement,alerte_visite_retard")
            .range(0, 99999),
          (supabase as any).from("clients")
            .select("id,nom_complet,nom,prenoms,parcelle_id,campement_id,village_id,localite,total_hectares,latitude,longitude")
            .range(0, 99999),
          (supabase as any).from("parcelles")
            .select("id,id_unique,nom,proprietaire_id,localisation_gps_lat,localisation_gps_lng,surface_totale_ha,surface_agricapital_ha,village,statut")
            .range(0, 99999),
          (supabase as any).from("campements").select("id,nom").range(0, 99999),
          (supabase as any).from("villages").select("id,nom").range(0, 99999),
          (supabase as any).from("proprietaires_terres").select("id,nom_complet,nom,prenoms,denomination_sociale,type_proprietaire").range(0, 99999),
        ]);
        if (plantRes.error) console.error("Carte dashboard — plantations:", plantRes.error);
        if (clientRes.error) console.error("Carte dashboard — clients:", clientRes.error);
        if (parcelRes.error) console.error("Carte dashboard — parcelles:", parcelRes.error);

        const plantations = plantRes.data || [];
        const clients = clientRes.data || [];
        const parcels = parcelRes.data || [];
        const owners = ownerRes.data || [];
        const ownerById = new Map<string, any>(owners.map((owner: any) => [owner.id, owner]));
        const campementById = new Map<string, any>((campementRes.data || []).map((row: any) => [row.id, row]));
        const villageById = new Map<string, any>((villageRes.data || []).map((row: any) => [row.id, row]));
        const clientById = new Map<string, any>(clients.map((c: any) => [c.id, c]));
        const clientsByParcel = new Map<string, any[]>();
        clients.forEach((c: any) => {
          if (!c.parcelle_id) return;
          clientsByParcel.set(c.parcelle_id, [...(clientsByParcel.get(c.parcelle_id) || []), c]);
        });
        const parcelById = new Map<string, any>(parcels.map((p: any) => [p.id, p]));
        const out: PlantationMarker[] = [];
        const sourceOnly: SourceLocation[] = [];
        const parcelsWithPlantation = new Set<string>();

        for (const p of plantations) {
          const parcel = parcelById.get(p.parcelle_id);
          const client = p.client_id ? clientById.get(p.client_id) : null;
          const owner = parcel?.proprietaire_id ? ownerById.get(parcel.proprietaire_id) : null;
          const ownerName = owner
            ? (owner.type_proprietaire === "personne_physique"
              ? formatRecipientName(owner.nom_complet, "client", owner.nom, owner.prenoms)
              : owner.denomination_sociale || owner.nom_complet)
            : null;
          const lat = num(p.latitude, p.localisation_gps_lat, client?.latitude, parcel?.localisation_gps_lat);
          const lng = num(p.longitude, p.localisation_gps_lng, client?.longitude, parcel?.localisation_gps_lng);
          if (!Number.isFinite(lat) || !Number.isFinite(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
            const reference = p.localisation_reference_plantation_id
              ? plantations.find((row: any) => row.id === p.localisation_reference_plantation_id)
              : null;
            const referenceClient = reference?.client_id ? clientById.get(reference.client_id) : null;
            if (p.localisation_source_url || reference) sourceOnly.push({
              id: p.id,
              label: (clientById.get(p.client_id) ? formatRecipientName(clientById.get(p.client_id).nom_complet, "client", clientById.get(p.client_id).nom, clientById.get(p.client_id).prenoms) : null) || ownerName || p.nom_plantation || p.id_unique || "Plantation",
              url: p.localisation_source_url || reference?.localisation_source_url || null,
              note: reference
                ? "À environ " + Number(p.localisation_distance_m || 0).toLocaleString("fr-FR") + " m de " + (referenceClient?.nom_complet || reference.nom_plantation || "la plantation de référence")
                : "Lien Google Maps enregistré ; coordonnées GPS à confirmer pour placer le repère sur la carte",
            });
            continue;
          }
          if (p.parcelle_id) parcelsWithPlantation.add(p.parcelle_id);
          const campement = campementById.get(client?.campement_id);
          const village = villageById.get(client?.village_id);
          const locality = campement?.nom || p.localite || client?.localite || village?.nom || p.village_nom || p.village || parcel?.village || "Localité non renseignée";
          const area = p.superficie_ha ?? p.surface_reellement_plantee ?? client?.total_hectares ?? parcel?.surface_totale_ha ?? parcel?.surface_agricapital_ha ?? 0;
          out.push({
            id: `plantation-${p.id}`, lat, lng,
            label: (client ? formatRecipientName(client.nom_complet, "client", client.nom, client.prenoms) : null) || ownerName || p.nom_plantation || p.id_unique || parcel?.id_unique || "Plantation",
            info: `Plantation • ${area} ha • ${locality} • Statut : ${p.statut_global || p.statut || "non renseigné"}`,
            color: p.alerte_non_paiement || p.alerte_visite_retard ? "#dc2626" : String(p.statut_global || p.statut || "").toLowerCase() === "en_production" ? "#15803d" : "#16a34a",
          });
        }

        for (const parcel of parcels) {
          if (parcelsWithPlantation.has(parcel.id)) continue;
          const lat = num(parcel.localisation_gps_lat);
          const lng = num(parcel.localisation_gps_lng);
          if (!Number.isFinite(lat) || !Number.isFinite(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) continue;
          const names = (clientsByParcel.get(parcel.id) || []).map((c) => formatRecipientName(c.nom_complet, "client", c.nom, c.prenoms)).filter(Boolean).join(", ");
          const owner = parcel.proprietaire_id ? ownerById.get(parcel.proprietaire_id) : null;
          const ownerName = owner
            ? (owner.type_proprietaire === "personne_physique"
              ? formatRecipientName(owner.nom_complet, "client", owner.nom, owner.prenoms)
              : owner.denomination_sociale || owner.nom_complet)
            : null;
          out.push({
            id: `parcel-${parcel.id}`, lat, lng,
            label: names || ownerName || parcel.nom || parcel.id_unique || "Parcelle",
            info: `${parcel.surface_agricapital_ha || parcel.surface_totale_ha || 0} ha${parcel.village ? ` • ${parcel.village}` : ""} • Statut : ${parcel.statut || "non renseigné"}`,
            color: ["disponible", "validee", "validée"].includes(String(parcel.statut || "").toLowerCase()) ? "#2563eb" : ["partiellement_attribuee", "partiellement attribuée"].includes(String(parcel.statut || "").toLowerCase()) ? "#d97706" : "#64748b",
          });
        }

        const mappedClientIds = new Set<string>();
        for (const p of plantations) if (p.client_id) mappedClientIds.add(p.client_id);
        for (const parcel of parcels) {
          for (const c of clientsByParcel.get(parcel.id) || []) mappedClientIds.add(c.id);
        }
        for (const client of clients) {
          if (mappedClientIds.has(client.id)) continue;
          const lat = num(client.latitude);
          const lng = num(client.longitude);
          if (!Number.isFinite(lat) || !Number.isFinite(lng) || lat < -90 || lat > 90 || lng < -180 || lng > 180) continue;
          const campement = campementById.get(client.campement_id);
          const village = villageById.get(client.village_id);
          const locality = campement?.nom || client.localite || village?.nom || "Localité non renseignée";
          out.push({
            id: `client-${client.id}`, lat, lng,
            label: formatRecipientName(client.nom_complet, "client", client.nom, client.prenoms) || "Client",
            info: `Site client • Localité : ${locality}`,
            color: "#2563eb",
          });
        }
        // Chaque plantation conserve son propre repère GPS : aucun regroupement,
        // même lorsque plusieurs sites sont proches ou partagent une même parcelle.
        if (active) {
          setMarkers(out);
          setSourceLocations(sourceOnly);
        }
      } catch (error) {
        console.error("Erreur lors du chargement des localisations de la carte:", error);
      } finally {
        if (active) setLoading(false);
      }
    };
    void fetchPlantations();
    return () => { active = false; };
  }, []);

  const siteCount = markers.reduce((total, marker) => total + (marker.members?.length || 1), 0) + sourceLocations.length;
  const mapFallback = "h-[220px] sm:h-[400px]";

  return (
    <Card>
      <CardHeader className="space-y-3 pb-2">
        <div className="flex min-w-0 items-center justify-between gap-2">
          <CardTitle className="flex min-w-0 items-center gap-2 text-sm sm:text-base">
            <MapPin className="h-4 w-4 shrink-0 text-primary" />
            <span>Carte du patrimoine agricole</span>
          </CardTitle>
          <span className="shrink-0 text-xs font-medium tabular-nums text-muted-foreground">{siteCount} site(s)</span>
        </div>
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-[11px] text-muted-foreground">
          <span className="inline-flex items-center gap-1.5"><i className="h-2.5 w-2.5 rounded-full bg-emerald-600"/>Plantations</span>
          <span className="inline-flex items-center gap-1.5"><i className="h-2.5 w-2.5 rounded-full bg-blue-600"/>Parcelles et clients</span>
          <span className="inline-flex items-center gap-1.5"><i className="h-2.5 w-2.5 rounded-full bg-amber-600"/>Parcelles à suivre</span>
          <span className="inline-flex items-center gap-1.5"><i className="h-2.5 w-2.5 rounded-full bg-red-600"/>Alerte</span>
        </div>
      </CardHeader>
      <CardContent className="p-2 sm:p-4">
        {loading ? (
          <div className={`${mapFallback} flex items-center justify-center rounded-lg bg-muted/50`}>
            <Loader2 className="h-7 w-7 animate-spin text-primary" />
            <span className="ml-2 text-sm text-muted-foreground">Chargement de la carte...</span>
          </div>
        ) : markers.length === 0 ? (
          <div className={`${mapFallback} flex flex-col items-center justify-center rounded-lg bg-muted/30`}>
            <MapPin className="mb-2 h-10 w-10 text-muted-foreground/50" />
            <p className="text-center text-sm text-muted-foreground">Aucune localisation GPS disponible</p>
          </div>
        ) : (
          <div className="h-[300px] w-full overflow-hidden rounded-lg border sm:h-[480px]">
              <InteractiveMap mode="view" markers={markers} height="100%" className="h-full w-full rounded-lg" />
            </div>
        )}
        {sourceLocations.length > 0 && (
          <div className="mt-3 space-y-2 rounded-lg border bg-muted/20 p-3">
            <p className="text-xs font-semibold">Localisations reçues — repères GPS à confirmer</p>
            <div className="grid gap-2 sm:grid-cols-2">
              {sourceLocations.map((location) => (
                <div key={location.id} className="min-w-0 rounded-md border bg-background p-2 text-xs">
                  <p className="font-medium">{location.label}</p>
                  <p className="mt-1 text-muted-foreground">{location.note}</p>
                  {location.url && <a className="mt-1 inline-block text-primary underline underline-offset-2" href={location.url} target="_blank" rel="noreferrer">Ouvrir la localisation Google Maps</a>}
                </div>
              ))}
            </div>
          </div>
        )}
      </CardContent>
    </Card>
  );
};
