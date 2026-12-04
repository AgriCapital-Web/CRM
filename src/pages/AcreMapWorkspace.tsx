import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  AlertTriangle, CheckCircle2, Crosshair, Download, LocateFixed, Loader2, MapPinned,
  Pause, Play, Plus, RefreshCw, Ruler, Satellite, Save, Scissors, Sprout, Trash2, UserRound,
} from "lucide-react";
import { toast } from "sonner";
import MainLayout from "@/components/layout/MainLayout";
import { MapView } from "@/components/acremap/MapView";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { supabase } from "@/integrations/supabase/client";
import { useAuth } from "@/hooks/useAuth";
import { usePermissions } from "@/hooks/usePermissions";
import {
  captureStaticPoint, DEFAULT_GPS_CONFIG, haversine, polygonAreaM2, WatchHandle,
  polygonPerimeterM, startWatch, validateFieldMeasurement,
} from "@/lib/acremap/gps";
import type { GpsPoint, MeasurementPoint } from "@/lib/acremap/types";
import { buildPlan } from "@/lib/acremap/morcellement-engine";
import { defaultConfig } from "@/lib/acremap/morcellement-v11";
import type { MorcConfig, PlanResult } from "@/lib/acremap/morcellement-v11";

type ParcelRow = Record<string, any>;
type LotRow = Record<string, any>;
type AcrePlan = PlanResult & {
  partage?: {
    axis: "horizontal" | "vertical";
    pctAC: number;
    partAC: unknown[];
    partProprio: unknown[];
    areaACm2: number;
    areaProprioM2: number;
  };
  voies: Array<PlanResult["voies"][number] & { areaM2?: number }>;
};

const fmtArea = (m2: number) => `${(m2 / 10000).toLocaleString("fr-FR", { minimumFractionDigits: 2, maximumFractionDigits: 4 })} ha`;
const fmtDistance = (m: number) => m >= 1000 ? `${(m / 1000).toLocaleString("fr-FR", { maximumFractionDigits: 3 })} km` : `${m.toLocaleString("fr-FR", { maximumFractionDigits: 1 })} m`;
const pointLabel = (index: number) => {
  let n = index + 1, label = "";
  while (n > 0) { n--; label = String.fromCharCode(65 + (n % 26)) + label; n = Math.floor(n / 26); }
  return label;
};
const parcelLabel = (parcel: ParcelRow) => parcel.reference || parcel.code_parcelle || parcel.nom || `Parcelle ${String(parcel.id).slice(0, 8)}`;
const lotLabel = (lot: LotRow) => lot.code_lot || lot.reference || `Lot ${lot.numero_h}`;
const mapPoints = (value: unknown): { lat: number; lng: number }[] => Array.isArray(value)
  ? value.filter((p: any) => Number.isFinite(Number(p?.lat)) && Number.isFinite(Number(p?.lng))).map((p: any) => ({ lat: Number(p.lat), lng: Number(p.lng) }))
  : [];

export default function AcreMapWorkspace() {
  const { user } = useAuth();
  const { can, loading: permissionsLoading } = usePermissions();
  const canMeasure = can("parcelles.create") || can("parcelles.update") || can("foncier.manage");
  const canUpdateParcel = can("parcelles.update") || can("foncier.manage");
  const canViewOwners = can("proprietaires.view");
  const watchRef = useRef<WatchHandle | null>(null);

  const [parcels, setParcels] = useState<ParcelRow[]>([]);
  const [owners, setOwners] = useState<ParcelRow[]>([]);
  const [lots, setLots] = useState<LotRow[]>([]);
  const [plans, setPlans] = useState<ParcelRow[]>([]);
  const [measurements, setMeasurements] = useState<ParcelRow[]>([]);
  const [selectedLotCode, setSelectedLotCode] = useState("");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [selectedParcelId, setSelectedParcelId] = useState("");
  const [ownerId, setOwnerId] = useState("");
  const [plantationType, setPlantationType] = useState("");
  const [points, setPoints] = useState<MeasurementPoint[]>([]);
  const [trace, setTrace] = useState<GpsPoint[]>([]);
  const [current, setCurrent] = useState<GpsPoint | null>(null);
  const [tracking, setTracking] = useState(false);
  const [capturing, setCapturing] = useState(false);
  const [captureProgress, setCaptureProgress] = useState({ current: 0, target: DEFAULT_GPS_CONFIG.staticSamples, accuracy: 0 });
  const [satellite, setSatellite] = useState(true);
  const [locateRequest, setLocateRequest] = useState(0);
  const [validation, setValidation] = useState<ReturnType<typeof validateFieldMeasurement> | null>(null);
  const [measurementId, setMeasurementId] = useState<string | null>(null);
  const [planConfig, setPlanConfig] = useState<MorcConfig>(defaultConfig());
  const [targetHa, setTargetHa] = useState(1);
  const [shareActive, setShareActive] = useState(false);
  const [partAcPct, setPartAcPct] = useState(60);
  const [mainRoad, setMainRoad] = useState(true);
  const [roadWidth, setRoadWidth] = useState(6);
  const [reserveActive, setReserveActive] = useState(false);
  const [reserveHa, setReserveHa] = useState(0.86);
  const [plan, setPlan] = useState<AcrePlan | null>(null);
  const [savedPlanId, setSavedPlanId] = useState<string | null>(null);
  const db = supabase as any;

  const selectedParcel = useMemo(() => parcels.find((p) => p.id === selectedParcelId) || null, [parcels, selectedParcelId]);
  const existingPolygon = useMemo(() => mapPoints(selectedParcel?.polygone_gps), [selectedParcel]);
  const selectedLot = useMemo(() => lots.find((lot) => lotLabel(lot) === selectedLotCode) || null, [lots, selectedLotCode]);
  const selectedLotPoints = useMemo(() => mapPoints(selectedLot?.bornes_gps?.length ? selectedLot.bornes_gps : selectedLot?.polygone_gps), [selectedLot]);
  const selectedLotSegments = useMemo(() => selectedLotPoints.map((point, index) => ({
    from: String(selectedLot?.bornes_gps?.[index]?.label || pointLabel(index)),
    to: String(selectedLot?.bornes_gps?.[(index + 1) % selectedLotPoints.length]?.label || pointLabel((index + 1) % selectedLotPoints.length)),
    distance: haversine(point, selectedLotPoints[(index + 1) % selectedLotPoints.length]),
  })), [selectedLotPoints, selectedLot]);
  const displayPerimeter = points.length ? points : existingPolygon;
  const areaM2 = points.length >= 3 ? polygonAreaM2(points) : Number(selectedParcel?.surface_totale_ha || 0) * 10000;
  const perimeterM = points.length >= 3 ? polygonPerimeterM(points) : 0;
  const segments = useMemo(() => points.map((point, index) => ({
    from: pointLabel(index),
    to: pointLabel((index + 1) % points.length),
    distance: points.length > 1 ? haversine(point, points[(index + 1) % points.length]) : 0,
    accuracy: point.accuracy,
  })), [points]);

  const loadParcels = useCallback(async () => {
    setLoading(true);
    const { data, error } = await db.from("parcelles").select("*").order("created_at", { ascending: false }).limit(500);
    if (error) toast.error("Impossible de charger les parcelles : " + error.message);
    else {
      const rows = data || [];
      setParcels(rows);
      setSelectedParcelId((currentId) => currentId && rows.some((row: ParcelRow) => row.id === currentId) ? currentId : rows[0]?.id || "");
    }
    if (canViewOwners) {
      const { data: ownerRows, error: ownerError } = await db.from("proprietaires_terres").select("id,nom,prenoms,nom_complet,telephone").order("nom_complet").limit(1000);
      if (!ownerError) setOwners(ownerRows || []);
    }
    setLoading(false);
  }, [db, canViewOwners]);

  const loadParcelRecords = useCallback(async (parcelId: string) => {
    if (!parcelId) { setLots([]); setPlans([]); setMeasurements([]); setSelectedLotCode(""); return; }
    const [lotResult, measurementResult, planResult] = await Promise.all([
      db.from("lots_hectares").select("*").eq("parcelle_id", parcelId).order("numero_h"),
      db.from("acremap_measurements").select("id,status,area_m2,perimeter_m,measured_at,created_at").eq("parcelle_id", parcelId).order("created_at", { ascending: false }).limit(12),
      db.from("acremap_morcellement_plans").select("id,reference,status,total_m2,target_m2,allocated_m2,created_at,conforme").eq("parcelle_id", parcelId).order("created_at", { ascending: false }).limit(10),
    ]);
    if (lotResult.error) toast.error("Chargement des lots impossible : " + lotResult.error.message);
    else setLots(lotResult.data || []);
    if (measurementResult.error) toast.error("Chargement des levés impossible : " + measurementResult.error.message);
    else setMeasurements(measurementResult.data || []);
    if (planResult.error) toast.error("Chargement des morcellements impossible : " + planResult.error.message);
    else setPlans(planResult.data || []);
    const lotRows = lotResult.data || [];
    setSelectedLotCode((current) => current && lotRows.some((lot: LotRow) => lotLabel(lot) === current) ? current : lotRows[0] ? lotLabel(lotRows[0]) : "");
  }, [db]);

  useEffect(() => { void loadParcels(); }, [loadParcels]);
  useEffect(() => { if (selectedParcelId) void loadParcelRecords(selectedParcelId); }, [selectedParcelId, loadParcelRecords]);
  useEffect(() => {
    setOwnerId(selectedParcel?.proprietaire_id || "");
    setPlantationType(selectedParcel?.plantation_type_culture || "");
    setPoints([]);
    setTrace([]);
    setValidation(null);
    setMeasurementId(null);
    setPlan(null);
    setSavedPlanId(null);
    setSelectedLotCode("");
  }, [selectedParcelId]);
  useEffect(() => () => watchRef.current?.stop(), []);

  const stopTracking = () => {
    watchRef.current?.stop();
    watchRef.current = null;
    setTracking(false);
  };

  const startTracking = () => {
    if (!canMeasure) return;
    if (!navigator.geolocation) { toast.error("La géolocalisation n'est pas disponible sur cet appareil."); return; }
    setMeasurementId(null);
    setPlan(null);
    setValidation(null);
    watchRef.current?.stop();
    watchRef.current = startWatch((raw, filtered) => {
      setCurrent(filtered);
      setTrace((previous) => {
        const last = previous[previous.length - 1];
        if (last && haversine(last, raw) < 2) return previous;
        return [...previous.slice(-3999), raw];
      });
    }, DEFAULT_GPS_CONFIG, (message) => toast.error(message));
    setTracking(true);
    toast.success("GPS actif. Déplacez-vous autour de la parcelle et relevez chaque sommet.");
  };

  const capturePoint = async () => {
    if (!canMeasure) return;
    setCapturing(true);
    try {
      const point = await captureStaticPoint(DEFAULT_GPS_CONFIG, (currentCount, target, accuracy) =>
        setCaptureProgress({ current: currentCount, target, accuracy }),
      );
      setPoints((previous) => [...previous, { ...point, index: previous.length + 1 }]);
      setMeasurementId(null);
      setValidation(null);
      setPlan(null);
      toast.success(`Sommet ${pointLabel(points.length)} enregistré (±${point.accuracy.toFixed(1)} m).`);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "La capture GPS a échoué.");
    } finally {
      setCapturing(false);
    }
  };

  const addManualPoint = (point: { lat: number; lng: number }) => {
    if (!canMeasure || tracking) return;
    setPoints((previous) => [...previous, {
      ...point, index: previous.length + 1, samples: 0, auto: false,
      accuracy: current?.accuracy || 15, ts: Date.now(),
    }]);
    setMeasurementId(null);
    setValidation(null);
    setPlan(null);
  };

  const undoPoint = () => {
    setPoints((previous) => previous.slice(0, -1));
    setMeasurementId(null);
    setValidation(null);
    setPlan(null);
  };

  const finishMeasurement = () => {
    stopTracking();
    const result = validateFieldMeasurement(points, {
      maxAcceptableAccuracyM: DEFAULT_GPS_CONFIG.maxAcceptableAccuracy,
      acceptedSamples: points.reduce((sum, point) => sum + point.samples, 0),
    });
    setValidation(result);
    if (!result.ok) {
      toast.error(result.issues.find((issue) => issue.level === "blocking")?.message || "Le contour doit être corrigé.");
      return;
    }
    toast.success(`Contour contrôlé : ${fmtArea(result.areaM2)} · ${fmtDistance(result.perimeterM)}.`);
  };

  const saveMeasurement = async () => {
    if (!selectedParcel || !user?.id || !canMeasure || !validation?.ok) return;
    setSaving(true);
    try {
      const deviceProfile = {
        userAgent: navigator.userAgent,
        platform: navigator.platform || "unknown",
        estimatedTier: "unknown",
        bestAccuracyM: Math.min(...points.map((point) => point.accuracy)),
        medianAccuracyM: [...points.map((point) => point.accuracy)].sort((a, b) => a - b)[Math.floor(points.length / 2)] || 0,
        samplesCount: points.reduce((sum, point) => sum + point.samples, 0),
      };
      const { data, error } = await db.rpc("acremap_save_measurement", {
        p_parcelle_id: selectedParcel.id,
        p_points: points,
        p_trace: trace,
        p_area_m2: validation.areaM2,
        p_perimeter_m: validation.perimeterM,
        p_device_profile: deviceProfile,
        p_qa: { issues: validation.issues, closureM: validation.closureM, minSegmentM: validation.minSegmentM, maxAccuracyM: validation.maxAccuracyM },
        p_notes: null,
      });
      if (error) throw error;
      setMeasurementId(data);
      setPlan(null);
      await loadParcelRecords(selectedParcel.id);
      toast.success("Levée GPS enregistrée et liée à la parcelle et à ses conventions.");
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Enregistrement du levé impossible.");
    } finally {
      setSaving(false);
    }
  };

  const generatePlan = () => {
    if (!measurementId || points.length < 3) { toast.error("Enregistrez d'abord un levé GPS validé."); return; }
    try {
      const config: MorcConfig = {
        ...defaultConfig(),
        cibleHa: targetHa,
        partageActif: shareActive,
        partAcPct,
        voiePrincipale: mainRoad,
        largeurVoieM: roadWidth,
        reserveActive,
        reserveM2: reserveHa * 10000,
      };
      const generated = buildPlan({ perimeter: points, config });
      const voies = generated.voies.map((voie) => ({
        ...voie,
        areaM2: voie.geo?.length ? polygonAreaM2(voie.geo) : 0,
      }));
      const lotsForShares = generated.lots.filter((lot) => lot.kind === "lot");
      const partage = {
        axis: generated.axis === "vertical" ? "vertical" as const : "horizontal" as const,
        pctAC: partAcPct,
        partAC: lotsForShares.filter((lot) => lot.part === "ac").map((lot) => lot.geo || []),
        partProprio: lotsForShares.filter((lot) => lot.part === "proprietaire").map((lot) => lot.geo || []),
        areaACm2: lotsForShares.filter((lot) => lot.part === "ac").reduce((sum, lot) => sum + lot.reelM2, 0),
        areaProprioM2: lotsForShares.filter((lot) => lot.part === "proprietaire").reduce((sum, lot) => sum + lot.reelM2, 0),
      };
      setPlan({ ...generated, voies, partage });
      setPlanConfig(config);
      setSavedPlanId(null);
      toast.success(`Plan calculé : ${generated.lots.filter((lot) => lot.kind === "lot").length} lots proposés.`);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Le morcellement n'a pas pu être calculé.");
    }
  };

  const savePlan = async () => {
    if (!selectedParcel || !measurementId || !plan || !canMeasure) return;
    if (!plan.conforme) { toast.error("Le plan n'est pas conforme. Corrigez le découpage avant de créer les lots."); return; }
    setSaving(true);
    try {
      const reference = `ACR-${new Date().toISOString().slice(0, 10).replace(/-/g, "")}-${String(selectedParcel.id).slice(0, 6).toUpperCase()}-${crypto.randomUUID().slice(0, 5).toUpperCase()}`;
      const voiesWithAreas = plan.voies.map((voie) => ({
        ...voie,
        areaM2: voie.geo && voie.geo.length >= 3 ? polygonAreaM2(voie.geo) : 0,
      }));
      const allocatedM2 = plan.lots.reduce((sum, lot) => sum + lot.reelM2, 0) + voiesWithAreas.reduce((sum, voie) => sum + voie.areaM2, 0);
      const resultPayload = {
        ...plan,
        voies: voiesWithAreas,
        allocatedM2,
        balanceErrorM2: plan.totalM2 - allocatedM2,
      };
      const { data, error } = await db.rpc("acremap_save_plan", {
        p_parcelle_id: selectedParcel.id,
        p_measurement_id: measurementId,
        p_reference: reference,
        p_config: planConfig,
        p_result: resultPayload,
      });
      if (error) throw error;
      setSavedPlanId(data?.planId || null);
      await loadParcelRecords(selectedParcel.id);
      toast.success(`${data?.lotsCreated || 0} lots créés et rattachés à la parcelle, au propriétaire et à la convention foncière.`);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Enregistrement du morcellement impossible.");
    } finally {
      setSaving(false);
    }
  };

  const saveParcelMetadata = async () => {
    if (!selectedParcel || !canUpdateParcel) return;
    setSaving(true);
    const { error } = await db.from("parcelles").update({
      proprietaire_id: ownerId || null,
      plantation_type_culture: plantationType.trim() || null,
      updated_by: user?.id || null,
      updated_at: new Date().toISOString(),
    }).eq("id", selectedParcel.id);
    setSaving(false);
    if (error) toast.error("Mise à jour de la parcelle impossible : " + error.message);
    else {
      setParcels((previous) => previous.map((parcel) => parcel.id === selectedParcel.id ? { ...parcel, proprietaire_id: ownerId || null, plantation_type_culture: plantationType.trim() || null } : parcel));
      toast.success("Propriétaire et plantation enregistrés sur la parcelle.");
    }
  };

  const exportCoordinates = () => {
    if (points.length < 2) return;
    const rows = [["Sommet", "Latitude", "Longitude", "Précision (m)", "Distance vers sommet suivant (m)"]];
    for (const [index, point] of points.entries()) rows.push([
      pointLabel(index), String(point.lat), String(point.lng), String(point.accuracy),
      String(haversine(point, points[(index + 1) % points.length])),
    ]);
    const csv = rows.map((row) => row.map((value) => `"${String(value).replace(/"/g, '""')}"`).join(";")).join("\n");
    const url = URL.createObjectURL(new Blob(["\uFEFF" + csv], { type: "text/csv;charset=utf-8" }));
    const link = document.createElement("a");
    link.href = url;
    link.download = `acremap-${parcelLabel(selectedParcel || {}).replace(/[^A-Za-z0-9_-]/g, "_")}-coordonnees.csv`;
    link.click();
    URL.revokeObjectURL(url);
  };

  const center = selectedParcel && Number.isFinite(Number(selectedParcel.localisation_gps_lat)) && Number.isFinite(Number(selectedParcel.localisation_gps_lng))
    ? { lat: Number(selectedParcel.localisation_gps_lat), lng: Number(selectedParcel.localisation_gps_lng) }
    : current ? { lat: current.lat, lng: current.lng } : { lat: 6.886, lng: -6.45 };
  const previewLots = plan?.lots.filter((lot) => lot.kind === "lot" && (lot.geo?.length || 0) >= 3).map((lot) => ({ code: lot.code, polygon: lot.geo || [] })) || [];
  const savedLotPolygons = lots.filter((lot) => Array.isArray(lot.polygone_gps) && lot.polygone_gps.length >= 3).map((lot) => ({ code: lot.code_lot || lot.reference || `Lot ${lot.numero_h}`, polygon: mapPoints(lot.polygone_gps) }));

  return (
    <MainLayout>
      <div className="w-full max-w-none space-y-3 px-1 py-2 sm:px-2">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-3">
            <div className="flex h-10 w-10 items-center justify-center overflow-hidden rounded-xl bg-background"><img src="https://raw.githubusercontent.com/AgriCapital-Web/AcreMap/76326433532757ea1f6e3d1b2c9e84259265cf44/src/assets/acremap-logo.png" alt="Logo AcreMap" loading="eager" className="h-full w-full object-contain" /></div>
            <div><h1 className="text-xl font-bold">AcreMap</h1><p className="text-xs text-muted-foreground">Levés GPS · délimitation · morcellement · lots</p></div>
          </div>
          <div className="flex items-center gap-2">
            <Select value={selectedParcelId} onValueChange={setSelectedParcelId}>
              <SelectTrigger className="w-[220px] max-w-[58vw]"><SelectValue placeholder="Choisir une parcelle" /></SelectTrigger>
              <SelectContent>{parcels.map((parcel) => <SelectItem key={parcel.id} value={parcel.id}>{parcelLabel(parcel)}</SelectItem>)}</SelectContent>
            </Select>
            <Button size="icon" variant="outline" title="Actualiser" onClick={() => { void loadParcels(); if (selectedParcelId) void loadParcelRecords(selectedParcelId); }}><RefreshCw className="h-4 w-4" /></Button>
          </div>
        </div>

        <div className="grid grid-cols-1 gap-3 xl:grid-cols-[minmax(0,1fr)_370px]">
          <Card className="min-w-0 overflow-hidden">
            <CardHeader className="flex flex-row items-center justify-between gap-2 p-3">
              <CardTitle className="flex items-center gap-2 text-sm"><Crosshair className="h-4 w-4" />Carte terrain</CardTitle>
              <div className="flex items-center gap-1">
                <Button size="icon" variant="outline" title="Centrer sur le GPS" onClick={() => setLocateRequest((value) => value + 1)}><LocateFixed className="h-4 w-4" /></Button>
                <Button size="icon" variant={satellite ? "secondary" : "outline"} title="Vue satellite" onClick={() => setSatellite((value) => !value)}><Satellite className="h-4 w-4" /></Button>
              </div>
            </CardHeader>
            <CardContent className="p-0">
              <MapView
                center={center}
                zoom={16}
                perimeter={displayPerimeter}
                trace={trace}
                guideTo={points.length >= 2 ? points[0] : null}
                current={current}
                currentAccuracy={current?.accuracy}
                satellite={satellite}
                lots={previewLots.length ? previewLots : savedLotPolygons}
                selectedLotCode={selectedLotCode}
                className="h-[52vh] min-h-[340px] w-full"
                onMapClick={addManualPoint}
                locateRequest={locateRequest}
              />
            </CardContent>
            <div className="flex flex-wrap items-center justify-between gap-2 border-t p-3">
              <div className="flex items-center gap-2 text-xs text-muted-foreground">
                <span className={`h-2 w-2 rounded-full ${tracking ? "bg-emerald-500" : "bg-muted-foreground/40"}`} />
                {tracking ? "GPS actif" : "GPS en pause"}
                {current && <span>· ±{current.accuracy.toFixed(1)} m</span>}
              </div>
              <div className="flex flex-wrap items-center gap-1.5">
                {canMeasure && !tracking && <Button size="sm" variant="outline" onClick={startTracking}><Play className="mr-1.5 h-4 w-4" />GPS</Button>}
                {canMeasure && tracking && <Button size="sm" variant="outline" onClick={stopTracking}><Pause className="mr-1.5 h-4 w-4" />Pause</Button>}
                {canMeasure && <Button size="sm" onClick={capturePoint} disabled={capturing || tracking}><Crosshair className="mr-1.5 h-4 w-4" />{capturing ? `${captureProgress.current}/${captureProgress.target}` : "Capturer sommet"}</Button>}
                {canMeasure && points.length > 0 && <Button size="icon" variant="outline" title="Annuler le dernier sommet" onClick={undoPoint}><Trash2 className="h-4 w-4" /></Button>}
                {canMeasure && points.length >= 3 && <Button size="sm" variant="secondary" onClick={finishMeasurement}><CheckCircle2 className="mr-1.5 h-4 w-4" />Fermer le contour</Button>}
                {canMeasure && points.length >= 3 && <Button size="sm" variant="outline" title="Exporter les coordonnées" onClick={exportCoordinates}><Download className="h-4 w-4" /></Button>}
              </div>
            </div>
          </Card>

          <div className="flex min-w-0 flex-col gap-3">
            <Card>
              <CardHeader className="p-3 pb-2"><CardTitle className="flex items-center gap-2 text-sm"><Ruler className="h-4 w-4" />Mesure GPS</CardTitle></CardHeader>
              <CardContent className="space-y-3 p-3 pt-0">
                <div className="grid grid-cols-2 gap-2">
                  <div className="rounded-lg bg-muted/50 p-2"><p className="text-[11px] text-muted-foreground">Superficie</p><p className="text-lg font-semibold tabular-nums">{fmtArea(areaM2)}</p></div>
                  <div className="rounded-lg bg-muted/50 p-2"><p className="text-[11px] text-muted-foreground">Périmètre</p><p className="text-lg font-semibold tabular-nums">{fmtDistance(perimeterM)}</p></div>
                </div>
                <div className="flex items-center justify-between text-xs text-muted-foreground"><span>{points.length} sommets · {trace.length} points de trace</span><span>{validation?.ok ? "Contour valide" : "Contour non validé"}</span></div>
                {validation?.issues.map((issue, index) => <div key={`${issue.code}-${index}`} className={`flex gap-2 rounded-md p-2 text-xs ${issue.level === "blocking" ? "bg-destructive/10 text-destructive" : "bg-amber-500/10 text-amber-700 dark:text-amber-300"}`}><AlertTriangle className="mt-0.5 h-3.5 w-3.5 shrink-0" />{issue.message}</div>)}
                {validation?.ok && !measurementId && canMeasure && <Button className="w-full" onClick={saveMeasurement} disabled={saving}><Save className="mr-2 h-4 w-4" />Enregistrer le levé</Button>}
                {measurementId && <Badge variant="secondary" className="w-full justify-center py-1">Levée enregistrée</Badge>}
                {points.length >= 3 && <Button variant="ghost" size="sm" className="w-full" onClick={() => { setPoints([]); setTrace([]); setValidation(null); setMeasurementId(null); setPlan(null); }}><Trash2 className="mr-2 h-4 w-4" />Effacer le relevé en cours</Button>}
              </CardContent>
            </Card>

            <Card>
              <CardHeader className="p-3 pb-2"><CardTitle className="flex items-center gap-2 text-sm"><UserRound className="h-4 w-4" />Propriétaire & plantation</CardTitle></CardHeader>
              <CardContent className="space-y-2 p-3 pt-0">
                {canViewOwners && <div className="space-y-1"><Label className="text-xs">Propriétaire foncier</Label><Select value={ownerId || "none"} onValueChange={(value) => setOwnerId(value === "none" ? "" : value)}><SelectTrigger><SelectValue placeholder="Sélectionner un propriétaire" /></SelectTrigger><SelectContent><SelectItem value="none">Non renseigné</SelectItem>{owners.map((owner) => <SelectItem key={owner.id} value={owner.id}>{owner.nom_complet || [owner.prenoms, owner.nom].filter(Boolean).join(" ")}</SelectItem>)}</SelectContent></Select></div>}
                <div className="space-y-1"><Label className="text-xs">Type de plantation / culture</Label><Input value={plantationType} onChange={(event) => setPlantationType(event.target.value)} placeholder="Hévéa, cacao, palmier..." disabled={!canUpdateParcel} /></div>
                {selectedParcel?.convention_id && <p className="text-[11px] text-muted-foreground">Convention foncière liée : {String(selectedParcel.convention_id).slice(0, 8)}…</p>}
                {canUpdateParcel && <Button size="sm" variant="outline" className="w-full" onClick={saveParcelMetadata} disabled={saving}><Save className="mr-2 h-4 w-4" />Enregistrer les informations</Button>}
              </CardContent>
            </Card>

            <Card>
              <CardHeader className="p-3 pb-2"><CardTitle className="flex items-center gap-2 text-sm"><Scissors className="h-4 w-4" />Morcellement intelligent</CardTitle></CardHeader>
              <CardContent className="space-y-3 p-3 pt-0">
                <div className="grid grid-cols-2 gap-2">
                  <div className="space-y-1"><Label className="text-xs">Surface cible par lot (ha)</Label><Input type="number" min="0.1" step="0.1" value={targetHa} onChange={(event) => setTargetHa(Math.max(0.1, Number(event.target.value) || 1))} /></div>
                  <div className="space-y-1"><Label className="text-xs">Largeur voie (m)</Label><Input type="number" min="1" step="0.5" value={roadWidth} onChange={(event) => setRoadWidth(Math.max(1, Number(event.target.value) || 6))} /></div>
                </div>
                <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={mainRoad} onChange={(event) => setMainRoad(event.target.checked)} />Prévoir une voie principale</label>
                <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={reserveActive} onChange={(event) => setReserveActive(event.target.checked)} />Prévoir une réserve foncière</label>
                {reserveActive && <div className="space-y-1"><Label className="text-xs">Surface de réserve (ha)</Label><Input type="number" min="0.1" step="0.1" value={reserveHa} onChange={(event) => setReserveHa(Math.max(0.1, Number(event.target.value) || 0.86))} /></div>}
                <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={shareActive} onChange={(event) => setShareActive(event.target.checked)} />Appliquer le partage AgriCapital / propriétaire</label>
                {shareActive && <div className="space-y-1"><Label className="text-xs">Part AgriCapital : {partAcPct}%</Label><Input type="range" min="0" max="100" step="5" value={partAcPct} onChange={(event) => setPartAcPct(Number(event.target.value))} /></div>}
                <Button className="w-full" variant="outline" onClick={generatePlan} disabled={!measurementId || !canMeasure}><Scissors className="mr-2 h-4 w-4" />Calculer le morcellement</Button>
                {plan && <div className="space-y-2 rounded-lg border p-2.5">
                  <div className="flex items-center justify-between"><span className="text-xs font-semibold">Plan calculé</span><Badge variant={plan.conforme ? "secondary" : "destructive"}>{plan.conforme ? "Conforme" : "À corriger"}</Badge></div>
                  <div className="grid grid-cols-2 gap-2 text-xs"><div><span className="text-muted-foreground">Lots proposés</span><p className="font-semibold">{plan.lots.filter((lot) => lot.kind === "lot").length}</p></div><div><span className="text-muted-foreground">Score global</span><p className="font-semibold">{Math.round(plan.score.global)} / 100</p></div></div>
                  <p className="text-xs text-muted-foreground">Surface levée : {fmtArea(plan.totalM2)} · Cible : {fmtArea(plan.cibleM2)}</p>
                  {canMeasure && <Button className="w-full" onClick={savePlan} disabled={saving || !plan.conforme || !measurementId}><Save className="mr-2 h-4 w-4" />Créer les lots dans le CRM</Button>}
                  {savedPlanId && <Badge variant="secondary" className="w-full justify-center">Morcellement enregistré</Badge>}
                </div>}
              </CardContent>
            </Card>

            <Card>
              <CardHeader className="p-3 pb-2"><CardTitle className="flex items-center gap-2 text-sm"><Sprout className="h-4 w-4" />Lots & historique</CardTitle></CardHeader>
              <CardContent className="space-y-2 p-3 pt-0">
                <div className="flex items-center justify-between text-xs"><span>Lots liés à la parcelle</span><Badge variant="outline">{lots.length}</Badge></div>
                {lots.length === 0 ? <p className="text-xs text-muted-foreground">Aucun lot enregistré sur cette parcelle.</p> : <div className="max-h-40 space-y-1 overflow-y-auto">{lots.map((lot) => <button type="button" key={lot.id} onClick={() => setSelectedLotCode(lotLabel(lot))} aria-pressed={selectedLotCode === lotLabel(lot)} className={`flex w-full items-center justify-between gap-2 rounded-md px-2 py-1.5 text-left text-xs transition-colors ${selectedLotCode === lotLabel(lot) ? "bg-primary/10 ring-1 ring-primary/30" : "bg-muted/40 hover:bg-muted"}`}><span className="min-w-0 truncate font-medium">{lotLabel(lot)}</span><span className="shrink-0">{fmtArea(Number(lot.surface_reelle_m2 || Number(lot.surface_ha || 0) * 10000))}</span><Badge variant="outline">{lot.part_morcellement || lot.part_type}</Badge></button>)}</div>}
                <div className="flex items-center justify-between pt-1 text-xs"><span>Derniers levés GPS</span><Badge variant="outline">{measurements.length}</Badge></div>
                {measurements.slice(0, 4).map((measurement) => <div key={measurement.id} className="flex items-center justify-between gap-2 text-[11px] text-muted-foreground"><span>{new Date(measurement.measured_at || measurement.created_at).toLocaleString("fr-FR")}</span><span>{fmtArea(Number(measurement.area_m2 || 0))}</span></div>)}
                <div className="flex items-center justify-between border-t pt-2 text-xs"><span>Morcellements enregistrés</span><Badge variant="outline">{plans.length}</Badge></div>
                {plans.length === 0 ? <p className="text-[11px] text-muted-foreground">Aucun morcellement enregistré.</p> : plans.slice(0, 5).map((item) => <div key={item.id} className="flex items-center justify-between gap-2 text-[11px]"><span className="min-w-0 truncate font-medium">{item.reference || "Plan de morcellement"}</span><span className="shrink-0 text-muted-foreground">{fmtArea(Number(item.total_m2 || 0))}</span><Badge variant={item.status === "validated" ? "secondary" : "outline"}>{item.status === "validated" ? "Validé" : item.status}</Badge></div>)}
                {selectedLot && selectedLotSegments.length > 0 && <div className="space-y-1 border-t pt-2">
                  <div className="flex items-center justify-between text-xs font-semibold"><span>{lotLabel(selectedLot)} · bornes</span><Badge variant="secondary">{selectedLotSegments.length}</Badge></div>
                  <div className="max-h-32 overflow-y-auto rounded-md border px-2">
                    {selectedLotSegments.map((segment, index) => <div key={index} className="flex items-center justify-between gap-2 border-b py-1.5 text-[10px] last:border-0"><span className="font-medium">{segment.from} → {segment.to}</span><span className="tabular-nums text-muted-foreground">{fmtDistance(segment.distance)}</span></div>)}
                  </div>
                </div>}
              </CardContent>
            </Card>
          </div>
        </div>

        {points.length > 1 && <Card>
          <CardHeader className="p-3 pb-2"><CardTitle className="text-sm">Distances entre sommets · fermeture du contour</CardTitle></CardHeader>
          <CardContent className="overflow-x-auto p-3 pt-0">
            <table className="w-full min-w-[420px] text-xs">
              <thead><tr className="border-b text-left text-muted-foreground"><th className="py-2">Segment</th><th className="py-2">Distance</th><th className="py-2">Précision GPS</th></tr></thead>
              <tbody>{segments.map((segment, index) => <tr key={index} className="border-b last:border-0"><td className="py-2 font-medium">{segment.from} → {segment.to}</td><td className="py-2 tabular-nums">{fmtDistance(segment.distance)}</td><td className="py-2 tabular-nums">±{segment.accuracy.toFixed(1)} m</td></tr>)}</tbody>
            </table>
          </CardContent>
        </Card>}
        {loading && <div className="flex items-center justify-center gap-2 py-6 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" />Chargement des parcelles…</div>}
        {!loading && parcels.length === 0 && <Card><CardContent className="p-6 text-center text-sm text-muted-foreground">Aucune parcelle accessible avec vos droits actuels.</CardContent></Card>}
        {permissionsLoading && <p className="text-center text-[11px] text-muted-foreground">Vérification des autorisations…</p>}
      </div>
    </MainLayout>
  );
}
