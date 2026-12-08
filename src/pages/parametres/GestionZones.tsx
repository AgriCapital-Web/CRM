import { useState, useEffect } from "react";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import SearchableSelect from "@/components/common/SearchableSelect";
import { Badge } from "@/components/ui/badge";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { Checkbox } from "@/components/ui/checkbox";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useRealtime } from "@/hooks/useRealtime";
import { MapPin, Plus, Trash2, Users } from "lucide-react";
import { getSafeErrorMessage } from "@/lib/safeError";
import TableSearchInput from "@/components/common/TableSearchInput";

interface ZoneAssignment {
  id: string;
  user_id: string;
  zone_type: string;
  zone_id: string;
  created_at: string;
  profile?: { nom_complet: string };
  zone_name?: string;
  role?: string;
}

const ZONE_TYPE_LABELS: Record<string, string> = {
  district: "District",
  region: "Région",
  departement: "Département",
  sous_prefecture: "Sous-préfecture",
};

const GestionZones = () => {
  const { toast } = useToast();
  const [assignments, setAssignments] = useState<ZoneAssignment[]>([]);
  const [users, setUsers] = useState<any[]>([]);
  const [roleZoneMap, setRoleZoneMap] = useState<Record<string, string>>({});
  const [roleNames, setRoleNames] = useState<Record<string, string>>({});
  const [assignableRoles, setAssignableRoles] = useState<Array<{ code: string; name: string }>>([]);
  const [zones, setZones] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [isFormOpen, setIsFormOpen] = useState(false);
  const [selectedRole, setSelectedRole] = useState<string>("");
  const [selectedUser, setSelectedUser] = useState<string>("");
  const [selectedZone, setSelectedZone] = useState<string>("");
  const [selectedZones, setSelectedZones] = useState<string[]>([]);
  const [editingAssignment, setEditingAssignment] = useState<ZoneAssignment | null>(null);
  const [search, setSearch] = useState("");

  useEffect(() => { fetchAll(); }, []);

  const fetchAll = async () => {
    try {
      const [{ data: assignData, error: assignError }, { data: profilesData, error: profilesError }, { data: rolesData, error: rolesError }, { data: roleDefs, error: roleDefsError }] = await Promise.all([
        (supabase as any).from("zone_assignments").select("*").order("created_at", { ascending: false }),
        (supabase as any).from("profiles").select("id, user_id, nom_complet, actif, region_id, departement, poste").eq("actif", true),
        (supabase as any).from("user_roles").select("user_id, role"),
        (supabase as any).from("app_roles").select("code, nom, niveau_couverture, libelle_couverture").eq("actif", true),
      ]);
      if (assignError) throw assignError;
      if (profilesError) throw profilesError;
      if (rolesError) throw rolesError;
      if (roleDefsError) throw roleDefsError;

      const zoneByRole: Record<string, string> = {};
      const nameByRole: Record<string, string> = {};
      const rolesWithCoverage: Array<{ code: string; name: string }> = [];
      (roleDefs || []).forEach((role: any) => {
        nameByRole[role.code] = role.nom || role.code;
        if (["region", "departement", "sous_prefecture", "district"].includes(role.niveau_couverture)) {
          zoneByRole[role.code] = role.niveau_couverture;
          rolesWithCoverage.push({ code: role.code, name: role.nom || role.code });
        }
      });
      setRoleZoneMap(zoneByRole);
      setRoleNames(nameByRole);
      setAssignableRoles(rolesWithCoverage);

      // Fetch all zone names
      const [{ data: districts }, { data: regions }, { data: depts }, { data: sps }] = await Promise.all([
        (supabase as any).from("v_geo_districts").select("id, nom").eq("est_actif_effectif", true),
        (supabase as any).from("v_geo_regions").select("id, nom").eq("est_active_effectif", true),
        (supabase as any).from("v_geo_departements").select("id, nom").eq("est_actif_effectif", true),
        (supabase as any).from("v_geo_sous_prefectures").select("id, nom").eq("est_active_effectif", true),
      ]);

      const zoneMap: Record<string, string> = {};
      [...(districts || []), ...(regions || []), ...(depts || []), ...(sps || [])].forEach((z: any) => {
        zoneMap[z.id] = z.nom;
      });

      const profileMap: Record<string, any> = {};
      (profilesData || []).forEach((p: any) => {
        if (p.user_id) profileMap[p.user_id] = p;
      });

      const rolesByUser: Record<string, string[]> = {};
      (rolesData || []).forEach((r: any) => {
        if (r.user_id && r.role) (rolesByUser[r.user_id] ||= []).push(r.role);
      });
      const enriched = (assignData || []).map((a: any) => {
        const userRoles = rolesByUser[a.user_id] || [];
        const matchingRole = userRoles.find((role) => zoneByRole[role] === a.zone_type) || userRoles.find((role) => !!zoneByRole[role]) || "";
        return { ...a, zone_name: zoneMap[a.zone_id] || "Inconnu", profile: { nom_complet: profileMap[a.user_id]?.nom_complet || "Inconnu" }, role: matchingRole };
      });

      setAssignments(enriched);

      // Build user list with their roles
      const usersWithRoles = (rolesData || [])
        .filter((r: any) => r.user_id && profileMap[r.user_id] && !!zoneByRole[r.role])
        .map((r: any) => ({
          user_id: r.user_id, role: r.role, nom_complet: profileMap[r.user_id]?.nom_complet, region_id: profileMap[r.user_id]?.region_id || null, departement: profileMap[r.user_id]?.departement || null, poste: profileMap[r.user_id]?.poste || null,
        }))
        .filter((item: any, index: number, arr: any[]) =>
          arr.findIndex((x) => x.user_id === item.user_id && x.role === item.role) === index
        );
      setUsers(usersWithRoles);
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    } finally {
      setLoading(false);
    }
  };

  useRealtime({ table: "zone_assignments", onChange: fetchAll });

  const fetchZonesForRole = async (role: string, targetUserId: string = selectedUser) => {
    const zoneType = roleZoneMap[role];
    if (!zoneType) return;

    let data: any[] = [];
    if (zoneType === "region") {
      const res = await (supabase as any).from("v_geo_regions").select("id, nom").eq("est_active_effectif", true).order("nom");
      data = res.data || [];
    } else if (zoneType === "district") {
      const res = await (supabase as any).from("v_geo_districts").select("id, nom").eq("est_actif_effectif", true).order("nom");
      data = res.data || [];
    } else if (zoneType === "departement") {
      const target = users.find((item: any) => item.user_id === targetUserId);
      if (!target?.region_id) { setZones([]); return; }
      const res = await (supabase as any).from("departements").select("id, nom, region_id").eq("est_actif", true).eq("region_id", target.region_id).order("nom");
      data = res.data || [];
    } else if (zoneType === "sous_prefecture") {
      const res = await (supabase as any).from("v_geo_sous_prefectures").select("id, nom").eq("est_active_effectif", true).order("nom");
      data = res.data || [];
    }
    setZones(data);
  };

  const handleRoleFilter = (role: string) => {
    setSelectedRole(role);
    setSelectedUser("");
    setSelectedZone("");
    setSelectedZones([]);
    fetchZonesForRole(role);
  };

  const handleAssign = async () => {
    if (!selectedUser || !selectedRole) return;
    const zoneType = roleZoneMap[selectedRole];
    const zoneIds = zoneType === "departement" ? selectedZones : (selectedZone ? [selectedZone] : []);
    if (!zoneIds.length) return;
    try {
      const currentRows = assignments.filter((item) => item.user_id === selectedUser && item.zone_type === zoneType);
      const currentByZone = new Map(currentRows.map((item) => [item.zone_id, item]));
      const toInsert = zoneIds.filter((id) => !currentByZone.has(id));
      const toRemove = currentRows.filter((item) => !zoneIds.includes(item.zone_id));
      if (toInsert.length) {
        const { error } = await (supabase as any).from("zone_assignments").insert(
          toInsert.map((zone_id) => ({ user_id: selectedUser, zone_type: zoneType, zone_id }))
        );
        if (error) throw error;
      }
      if (toRemove.length) {
        const { error } = await (supabase as any).from("zone_assignments").delete().in("id", toRemove.map((item) => item.id));
        if (error) throw error;
      }
      toast({ title: "Succès", description: editingAssignment ? "Assignation mise à jour" : "Zones assignées avec succès" });
      setIsFormOpen(false);
      setSelectedUser("");
      setSelectedZone("");
      setSelectedZones([]);
      setEditingAssignment(null);
      await fetchAll();
    } catch (error: any) {
      const errorCode = String(error?.code || "");
      const errorMessage = String(error?.message || "");
      if (errorCode === "23505" || /duplicate|unique constraint/i.test(errorMessage)) {
        toast({ variant: "destructive", title: "Zone déjà assignée", description: "Une ou plusieurs zones sont déjà assignées à cet utilisateur." });
      } else if (errorCode === "23514" && /niveau de couverture/i.test(errorMessage)) {
        toast({ variant: "destructive", title: "Niveau de couverture incompatible", description: errorMessage });
      } else {
        toast({ variant: "destructive", title: "Échec de l’assignation", description: getSafeErrorMessage(error) });
      }
    }
  };

  const handleRemove = async (id: string) => {
    try {
      const { error } = await (supabase as any).from("zone_assignments").delete().eq("id", id);
      if (error) throw error;
      toast({ title: "Succès", description: "Assignation supprimée" });
      fetchAll();
    } catch (error: any) {
      toast({ variant: "destructive", title: "Erreur", description: getSafeErrorMessage(error) });
    }
  };

  const filteredUsers = selectedRole ? users.filter(u => u.role === selectedRole) : users;
  const filteredAssignments = assignments.filter(a =>
    (!selectedRole || a.role === selectedRole) &&
    JSON.stringify(a).toLowerCase().includes(search.trim().toLowerCase())
  );

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <MapPin className="h-5 w-5" />
            Assignation des Zones de Couverture
          </CardTitle>
          
        </CardHeader>
        <CardContent>
          <div className="flex flex-col sm:flex-row gap-4 mb-6">
            <TableSearchInput value={search} onChange={setSearch} placeholder="Rechercher une assignation…" />
            <Select value={selectedRole} onValueChange={handleRoleFilter}>
              <SelectTrigger className="w-full sm:w-[250px]">
                <SelectValue placeholder="Filtrer par rôle" />
              </SelectTrigger>
              <SelectContent>
                {assignableRoles.map((role) => <SelectItem key={role.code} value={role.code}>{role.name}</SelectItem>)}
              </SelectContent>
            </Select>

            <Dialog open={isFormOpen} onOpenChange={(open) => { setIsFormOpen(open); if (!open) setEditingAssignment(null); }}>
              <DialogTrigger asChild>
                <Button disabled={!selectedRole} onClick={() => { setEditingAssignment(null); setSelectedUser(""); setSelectedZone(""); setSelectedZones([]); setZones([]); }}>
                  <Plus className="mr-2 h-4 w-4" />
                  Assigner une zone
                </Button>
              </DialogTrigger>
              <DialogContent className="max-h-[90dvh] overscroll-contain overflow-y-auto">
                <DialogHeader>
                  <DialogTitle>{editingAssignment ? "Modifier l'assignation" : "Assigner une zone"}</DialogTitle>
                </DialogHeader>
                <div className="space-y-4">
                  <div>
                    <Label>Utilisateur ({roleNames[selectedRole] || selectedRole})</Label>
                    <Select value={selectedUser} onValueChange={(value) => { setSelectedUser(value); setSelectedZone(""); const current = assignments.filter((item) => item.user_id === value && item.zone_type === roleZoneMap[selectedRole]); setSelectedZones(current.map((item) => item.zone_id)); void fetchZonesForRole(selectedRole, value); }}>
                      <SelectTrigger>
                        <SelectValue placeholder="Sélectionner" />
                      </SelectTrigger>
                      <SelectContent>
                        {filteredUsers.map(u => (
                          <SelectItem key={u.user_id} value={u.user_id}>{u.nom_complet}</SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </div>
                  <div className="space-y-2">
                    <Label>{ZONE_TYPE_LABELS[roleZoneMap[selectedRole]] || "Zone"}{roleZoneMap[selectedRole] === "departement" ? "s à couvrir" : ""}</Label>
                    {roleZoneMap[selectedRole] === "departement" ? (
                      !selectedUser ? <p className="text-xs text-muted-foreground">Sélectionnez d’abord l’utilisateur pour afficher les départements de sa région.</p> :
                      !users.find((item: any) => item.user_id === selectedUser)?.region_id ? <p className="text-xs text-amber-700">Aucune région n’est renseignée dans le profil de cet utilisateur. Complétez son affectation régionale avant de choisir ses départements.</p> :
                      zones.length ? <div className="max-h-56 space-y-1 overflow-y-auto rounded-lg border bg-muted/20 p-2">
                        {zones.map((zone) => <label key={zone.id} className="flex cursor-pointer items-center gap-2 rounded-md px-2 py-1.5 text-sm hover:bg-background">
                          <Checkbox checked={selectedZones.includes(zone.id)} onCheckedChange={(checked) => setSelectedZones((current) => checked === true ? [...current, zone.id] : current.filter((id) => id !== zone.id))} />
                          <span>{zone.nom}</span>
                        </label>)}
                      </div> : <p className="text-xs text-muted-foreground">Aucun département actif n’est disponible dans la région de cet utilisateur.</p>
                    ) : (
                      <Select value={selectedZone} onValueChange={setSelectedZone}>
                        <SelectTrigger><SelectValue placeholder="Sélectionner" /></SelectTrigger>
                        <SelectContent>{zones.map(z => <SelectItem key={z.id} value={z.id}>{z.nom}</SelectItem>)}</SelectContent>
                      </Select>
                    )}
                    {roleZoneMap[selectedRole] === "departement" && <p className="text-[11px] text-muted-foreground">{selectedZones.length} département(s) sélectionné(s) · {users.find((item: any) => item.user_id === selectedUser)?.departement || "Département d’activité non renseigné"} · {users.find((item: any) => item.user_id === selectedUser)?.poste || "Poste non renseigné"}</p>}
                  </div>
                  <Button onClick={handleAssign} disabled={!selectedUser || (roleZoneMap[selectedRole] === "departement" ? !selectedZones.length : !selectedZone)} className="w-full">
                    {editingAssignment ? "Enregistrer" : "Assigner"}
                  </Button>
                </div>
              </DialogContent>
            </Dialog>
          </div>

          {loading ? (
            <p className="text-center py-8">Chargement…</p>
          ) : (
            <div className="border rounded-lg">
              <Table searchable={false}>
                <TableHeader>
                  <TableRow>
                    <TableHead>Utilisateur</TableHead>
                    <TableHead>Rôle</TableHead>
                    <TableHead>Type de zone</TableHead>
                    <TableHead>Zone</TableHead>
                    <TableHead>Actions</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {filteredAssignments.length === 0 ? (
                    <TableRow>
                      <TableCell colSpan={5} className="text-center py-8 text-muted-foreground">
                        {selectedRole ? "Aucune assignation pour ce rôle" : "Sélectionnez un rôle pour commencer"}
                      </TableCell>
                    </TableRow>
                  ) : (
                    filteredAssignments.map(a => (
                      <TableRow key={a.id}>
                        <TableCell className="font-medium">{a.profile?.nom_complet}</TableCell>
                        <TableCell>
                          <Badge variant="secondary">{roleNames[a.role || ""] || a.role}</Badge>
                        </TableCell>
                        <TableCell>{ZONE_TYPE_LABELS[a.zone_type]}</TableCell>
                        <TableCell>{a.zone_name}</TableCell>
                        <TableCell>
                          <div className="flex items-center gap-1">
                          <Button variant="ghost" size="sm" onClick={() => {
                            setEditingAssignment(a);
                            setSelectedRole(a.role || "");
                            setSelectedUser(a.user_id);
                            setSelectedZone(a.zone_id);
                            const current = assignments.filter((item) => item.user_id === a.user_id && item.zone_type === a.zone_type);
                            setSelectedZones(current.map((item) => item.zone_id));
                            fetchZonesForRole(a.role || "", a.user_id);
                            setIsFormOpen(true);
                          }}>Modifier</Button>
                          <Button variant="ghost" size="icon" onClick={() => handleRemove(a.id)} className="text-destructive hover:text-destructive">
                            <Trash2 className="h-4 w-4" />
                          </Button>
                        </div>
                        </TableCell>
                      </TableRow>
                    ))
                  )}
                </TableBody>
              </Table>
            </div>
          )}

          <div className="mt-4 pt-4 border-t">
            <p className="text-sm text-muted-foreground">
              💡 {assignments.length} assignation(s) géographique(s) au total</p>
          </div>
        </CardContent>
      </Card>
    </div>
  );
};

export default GestionZones;
