import { Card,CardContent,CardHeader,CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select,SelectContent,SelectItem,SelectTrigger,SelectValue } from "@/components/ui/select";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import GeographieCascade from "@/components/common/GeographieCascade";
import CountryNationalitySelect from "@/components/common/CountryNationalitySelect";
import { useSystemReferences } from "@/hooks/useSystemReferences";
import { EtapeDocumentsContratsDynamiques } from "@/components/forms/acquisition/EtapeDocumentsContratsDynamiques";
import SignaturePad from "@/components/common/SignaturePad";

interface Props{formData:any;updateFormData:(data:any)=>void;}

const upperName=(value:string)=>value.toLocaleUpperCase("fr-FR");

export const EtapeClientDynamique=({formData,updateFormData}:Props)=>{
 const { byCategory: refs } = useSystemReferences(["statut_marital", "type_personne", "nature_organisation", "civilite"]);
 const typePersonne = formData.type_personne || refs("type_personne")[0]?.code || "";
 const isPhysical = typePersonne === "personne_physique";
 const isFamily = typePersonne === "famille_informelle";
 const isOrganisation = typePersonne === "personne_morale";

 const phone=(field:"telephone"|"whatsapp",label:string)=> <CountryPhoneInput label={label} required={field==="telephone"} countryCode={formData[field+"_indicatif"]||undefined} localValue={formData[field+"_local"]||formData[field]||""} onChange={v=>updateFormData({[field+"_indicatif"]:v.callingCode,[field+"_local"]:v.localValue,[field]:v.internationalValue})}/>;
 return <div className="space-y-4">
  <Card><CardHeader><CardTitle>Type de client</CardTitle></CardHeader><CardContent className="space-y-4"><div><Label>Type de personne *</Label><Select value={typePersonne} onValueChange={v=>updateFormData({type_personne:v})}><SelectTrigger><SelectValue placeholder="Sélectionner le type"/></SelectTrigger><SelectContent>{refs("type_personne").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select></div></CardContent></Card>
  <EtapeDocumentsContratsDynamiques formData={formData} updateFormData={updateFormData} showIdentityAndContracts={true} showSignedContract={false} showAdditionalDocuments={false}/>
  {isOrganisation && <Card><CardHeader><CardTitle>Identité de l’organisation</CardTitle></CardHeader><CardContent className="space-y-4"><div><Label>Dénomination sociale *</Label><Input value={formData.denomination_sociale||""} onChange={e=>updateFormData({denomination_sociale:e.target.value.trimStart()})} placeholder="Nom officiel de l’organisation"/></div><div className="grid grid-cols-1 min-[640px]:grid-cols-2 gap-4"><div><Label>Nature de l’organisation *</Label><Select value={formData.nature_organisation_code||""} onValueChange={v=>updateFormData({nature_organisation_code:v})}><SelectTrigger><SelectValue placeholder="Sélectionner"/></SelectTrigger><SelectContent>{refs("nature_organisation").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select></div><div><Label>Forme juridique</Label><Input value={formData.forme_juridique_code||""} onChange={e=>updateFormData({forme_juridique_code:e.target.value})} placeholder="SARL, SA, GIE…"/></div></div><div className="grid grid-cols-1 min-[640px]:grid-cols-3 gap-4"><div><Label>Numéro d’enregistrement</Label><Input value={formData.numero_enregistrement||""} onChange={e=>updateFormData({numero_enregistrement:e.target.value})}/></div><div><Label>Sigle</Label><Input value={formData.sigle||""} onChange={e=>updateFormData({sigle:e.target.value})}/></div><div><Label>Date de création</Label><Input type="date" value={formData.date_creation||""} onChange={e=>updateFormData({date_creation:e.target.value})}/></div></div><div className="grid grid-cols-1 min-[420px]:grid-cols-2 gap-4"><div><Label>Nom du responsable légal *</Label><Input value={formData.responsable_legal_nom||""} onChange={e=>updateFormData({responsable_legal_nom:upperName(e.target.value)})}/></div><div><Label>Prénoms du responsable légal *</Label><Input value={formData.responsable_legal_prenoms||""} onChange={e=>updateFormData({responsable_legal_prenoms:upperName(e.target.value)})}/></div></div><div><Label>Nombre de membres</Label><Input type="number" min="1" value={formData.nombre_membres??""} onChange={e=>updateFormData({nombre_membres:e.target.value?Number(e.target.value):null})}/></div></CardContent></Card>}
  {isFamily && <Card><CardHeader><CardTitle>Famille ou groupement informel</CardTitle></CardHeader><CardContent className="space-y-4">
    <div><Label>Nom du groupe / de la famille *</Label><Input value={formData.denomination_sociale||formData.nom_complet||""} onChange={e=>updateFormData({denomination_sociale:e.target.value,nom_complet:e.target.value})} placeholder="Nom usuel du groupe"/></div>
    <div><Label>Nature du groupement *</Label><Select value={formData.nature_organisation_code||""} onValueChange={v=>updateFormData({nature_organisation_code:v})}><SelectTrigger><SelectValue placeholder="Sélectionner"/></SelectTrigger><SelectContent>{refs("nature_organisation").filter((r:any)=>["communaute","autre"].includes(r.code)).map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select><p className="text-xs text-muted-foreground">Ce choix détermine les justificatifs à fournir pour le groupement.</p></div>
    <div className="grid grid-cols-1 min-[420px]:grid-cols-2 gap-4"><div><Label>Nom du représentant principal *</Label><Input value={formData.responsable_legal_nom||""} onChange={e=>updateFormData({responsable_legal_nom:upperName(e.target.value)})}/></div><div><Label>Prénoms du représentant principal *</Label><Input value={formData.responsable_legal_prenoms||formData.prenoms||""} onChange={e=>updateFormData({responsable_legal_prenoms:upperName(e.target.value),prenoms:upperName(e.target.value)})}/></div></div>
    <div><Label>Nombre de membres *</Label><Input type="number" min="2" value={formData.nombre_membres??""} onChange={e=>updateFormData({nombre_membres:e.target.value?Number(e.target.value):null})}/></div>
  </CardContent></Card>}
  {isPhysical && <Card><CardHeader><CardTitle>Identité du client</CardTitle></CardHeader><CardContent className="space-y-4">
   <div className="grid grid-cols-1 lg:grid-cols-[minmax(72px,.65fr)_minmax(0,1.25fr)_minmax(0,1.25fr)_minmax(0,1fr)] gap-2"><div className="min-w-0"><Label>Civilité *</Label><Select value={formData.civilite||""} onValueChange={v=>updateFormData({civilite:v})}><SelectTrigger><SelectValue placeholder="Choisir"/></SelectTrigger><SelectContent>{refs("civilite").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select></div><div className="min-w-0"><Label>Nom *</Label><Input value={formData.nom||""} onChange={e=>updateFormData({nom:upperName(e.target.value)})}/></div><div className="min-w-0"><Label>Prénom *</Label><Input value={formData.prenoms||""} onChange={e=>updateFormData({prenoms:upperName(e.target.value)})}/></div><div className="min-w-0"><Label>Situation matrimoniale *</Label><Select value={formData.statut_marital||""} onValueChange={v=>updateFormData({statut_marital:v})}><SelectTrigger><SelectValue placeholder="Choisir"/></SelectTrigger><SelectContent>{refs("statut_marital").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}<SelectItem value="concubinage">Concubinage</SelectItem></SelectContent></Select></div></div>
   <div className="grid grid-cols-1 lg:grid-cols-3 gap-2"><div><Label>Date de naissance *</Label><Input type="date" value={formData.date_naissance||""} onChange={e=>updateFormData({date_naissance:e.target.value})}/></div><div><Label>Lieu de naissance *</Label><Input value={formData.lieu_naissance||""} onChange={e=>updateFormData({lieu_naissance:upperName(e.target.value)})}/></div><CountryNationalitySelect label="Nationalité" required value={formData.nationalite} onChange={v=>updateFormData({nationalite:v})} /></div>
  </CardContent></Card>}


  <Card><CardHeader><CardTitle>Coordonnées et résidence</CardTitle></CardHeader><CardContent className="space-y-4">
   <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
    <div className="min-w-0">{phone("telephone","Téléphone principal *")}</div>
    <div className="min-w-0">{phone("whatsapp","WhatsApp")}</div>
   </div>
   <div className="grid grid-cols-1 md:grid-cols-3 gap-3"><div className="min-w-0"><Label>Email</Label><Input type="email" value={formData.email||""} onChange={e=>updateFormData({email:e.target.value})}/></div>
   <GeographieCascade className="grid grid-cols-1 gap-2" districtId={formData.district_id} regionId={formData.region_id} showRegion={false} showDepartement={false} showSousPrefecture={false} showVillage={false} required onChange={(g)=>updateFormData({district_id:g.districtId||"",region_id:g.regionId||"",departement_id:g.departementId||"",sous_prefecture_id:g.sousPrefectureId||"",village_id:g.villageId||""})}/>
   <div className="min-w-0"><Label>Adresse complète *</Label><Input value={formData.domicile||""} onChange={e=>updateFormData({domicile:e.target.value})} placeholder="Quartier, rue, campement, commune, ville et pays"/></div></div>
   <GeographieCascade className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-2" showDistrict={false} districtId={formData.district_id} regionId={formData.region_id} departementId={formData.departement_id} sousPrefectureId={formData.sous_prefecture_id} villageId={formData.village_id} required onChange={(g)=>updateFormData({district_id:g.districtId||formData.district_id||"",region_id:g.regionId||"",departement_id:g.departementId||"",sous_prefecture_id:g.sousPrefectureId||"",village_id:g.villageId||""})}/>
  </CardContent></Card>
  
  {String(formData.contract_signature_mode||"online")==="online" && <Card><CardHeader><CardTitle>Signature électronique du client</CardTitle></CardHeader><CardContent className="space-y-2"><p className="text-sm text-muted-foreground">Le signataire appose sa signature ici. Elle sera intégrée au contrat généré à l’étape de confirmation.</p><SignaturePad initialValue={formData.client_signature_data_url||null} onChange={(dataUrl)=>updateFormData({client_signature_data_url:dataUrl})}/></CardContent></Card>}

 </div>;
};