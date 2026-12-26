import { useEffect } from "react";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Checkbox } from "@/components/ui/checkbox";
import { FileUploadVisual } from "@/components/ui/file-upload-visual";
import CountryPhoneInput from "@/components/common/CountryPhoneInput";
import CountryNationalitySelect from "@/components/common/CountryNationalitySelect";
import PieceTypeSelect from "@/components/common/PieceTypeSelect";
import RelationshipSelect from "@/components/common/RelationshipSelect";
import { useSystemReferences } from "@/hooks/useSystemReferences";
interface Props{formData:any;updateFormData:(data:any)=>void}

const upperName=(value:string)=>value.toLocaleUpperCase("fr-FR");

export const EtapeRepresentantDynamique=({formData,updateFormData}:Props)=>{
 const { byCategory: refs } = useSystemReferences(["representant_qualite","civilite"]);
 const isOrganisation=formData.type_personne==="personne_morale";
 const isFamily=formData.type_personne==="famille_informelle";
 const representativeRequired=isOrganisation||isFamily;
 const active=Boolean(formData.has_representant)||representativeRequired;
 useEffect(()=>{
  if(representativeRequired&&!formData.has_representant) updateFormData({
   has_representant:true,has_cotitulaire:true,
   representant_type:formData.representant_type||(isOrganisation?"representant_legal":"representant_principal"),
   representant_nom:formData.representant_nom||formData.responsable_legal_nom||"",
   representant_prenoms:formData.representant_prenoms||formData.responsable_legal_prenoms||"",
  });
 },[representativeRequired,formData.has_representant,formData.representant_type,formData.representant_nom,formData.representant_prenoms,formData.responsable_legal_nom,formData.responsable_legal_prenoms,updateFormData,isOrganisation]);
 const signatureMode=String(formData.contract_signature_mode||"online");
 const file=(field:string,label:string,ocr=false)=><FileUploadVisual label={label} field={field} accept=".pdf,image/*" required currentFile={formData[field+"_file"]||null} currentPreview={formData[field+"_preview"]||""} onFileChange={(f,v,p)=>updateFormData({[field+"_file"]:v,[field+"_preview"]:p})} onIdentityDataDetected={ocr?(data)=>{const patch:any={};for(const [source,target] of [["type_piece","representant_type_piece"],["nom","representant_nom"],["prenoms","representant_prenoms"],["date_naissance","representant_date_naissance"],["lieu_naissance","representant_lieu_naissance"],["numero_piece","representant_numero_piece"]] as const)if(data[source]&&!String(formData[target]||"").trim())patch[target]=data[source];if(Object.keys(patch).length)updateFormData(patch);}:undefined} identityDocumentType={formData.representant_type_piece} silentOcr={ocr}/>;
 return <div className="space-y-6">
  <Card><CardHeader><CardTitle>{isOrganisation?"Représentant légal":isFamily?"Représentant principal":"Cotitulaire ou mandataire"}</CardTitle></CardHeader><CardContent>{representativeRequired?<p className="text-sm text-muted-foreground">L’identité complète du {isOrganisation?"représentant légal":"représentant principal"} est obligatoire pour ce type de client.</p>:<div className="flex items-center gap-2"><Checkbox id="has_representant" checked={active} onCheckedChange={v=>updateFormData({has_representant:Boolean(v),has_cotitulaire:Boolean(v)})}/><Label htmlFor="has_representant">Ajouter un cotitulaire ou un mandataire</Label></div>}</CardContent></Card>
  {active&&<Card><CardHeader><CardTitle>{isOrganisation?"Identité du représentant légal":isFamily?"Identité du représentant principal":"Identité du cotitulaire / mandataire"}</CardTitle></CardHeader><CardContent className="space-y-4">
   <div className="grid grid-cols-1 min-[560px]:grid-cols-2 xl:grid-cols-3 gap-4"><div><Label>Qualité *</Label><Select value={formData.representant_type||""} onValueChange={v=>updateFormData({representant_type:v,...(v!=="mandataire"?{doc_procuration_representant_file:null,doc_procuration_representant_preview:""}:{})})}><SelectTrigger><SelectValue placeholder="Sélectionner"/></SelectTrigger><SelectContent>{refs("representant_qualite").filter((r:any)=>isOrganisation?["representant_legal","cotitulaire","mandataire"].includes(r.code):isFamily?["representant_principal","cotitulaire","mandataire"].includes(r.code):["cotitulaire","mandataire"].includes(r.code)).map((r:any)=><SelectItem key={r.id} value={r.code}>{isOrganisation&&r.code==="cotitulaire"?"Co-représentant":r.libelle}</SelectItem>)}</SelectContent></Select></div><div><Label>Lien avec le Client</Label><RelationshipSelect value={formData.representant_lien||""} onChange={v=>updateFormData({representant_lien:v})}/></div><div><Label>Civilité</Label><Select value={formData.representant_civilite||""} onValueChange={v=>updateFormData({representant_civilite:v})}><SelectTrigger><SelectValue placeholder="Sélectionner"/></SelectTrigger><SelectContent>{refs("civilite").map((r:any)=><SelectItem key={r.id} value={r.code}>{r.libelle}</SelectItem>)}</SelectContent></Select></div></div>
   <div className="grid grid-cols-1 min-[420px]:grid-cols-2 gap-4"><div><Label>Nom *</Label><Input value={formData.representant_nom||""} onChange={e=>updateFormData({representant_nom:upperName(e.target.value)})}/></div><div><Label>Prénoms *</Label><Input value={formData.representant_prenoms||""} onChange={e=>updateFormData({representant_prenoms:upperName(e.target.value)})}/></div></div>
   <div className="grid grid-cols-1 min-[560px]:grid-cols-2 xl:grid-cols-3 gap-4"><div><Label>Date de naissance</Label><Input type="date" value={formData.representant_date_naissance||""} onChange={e=>updateFormData({representant_date_naissance:e.target.value})}/></div><div><Label>Lieu de naissance</Label><Input value={formData.representant_lieu_naissance||""} onChange={e=>updateFormData({representant_lieu_naissance:e.target.value})}/></div><CountryNationalitySelect label="Nationalité" value={formData.representant_nationalite} onChange={v=>updateFormData({representant_nationalite:v})} /></div>
  </CardContent></Card>}
  {active&&<Card><CardHeader><CardTitle>Identité et photos du {isOrganisation?"représentant légal":isFamily?"représentant principal":"cotitulaire / mandataire"}</CardTitle></CardHeader><CardContent className="space-y-4">
   <div className="grid grid-cols-1 min-[560px]:grid-cols-2 xl:grid-cols-3 gap-4"><div><Label>Type de pièce *</Label><PieceTypeSelect value={formData.representant_type_piece||""} onChange={v=>updateFormData({representant_type_piece:v})}/></div><div><Label>Numéro de pièce *</Label><Input value={formData.representant_numero_piece||""} onChange={e=>updateFormData({representant_numero_piece:e.target.value})}/></div><div><Label>Date de délivrance</Label><Input type="date" value={formData.representant_date_delivrance||""} onChange={e=>updateFormData({representant_date_delivrance:e.target.value})}/></div></div>
   {!formData.__public_mode&&<div className="grid grid-cols-2 gap-2 sm:grid-cols-3">{file("representant_piece_recto","Recto *",true)}{file("representant_piece_verso","Verso *")}{file("representant_photo_profil",`Photo du ${isOrganisation?"représentant légal":isFamily?"représentant principal":"cotitulaire / mandataire"} *`)}</div>}
   {!formData.__public_mode&&formData.representant_type==="mandataire"&&signatureMode!=="online"&&<FileUploadVisual label="Procuration / mandat signé *" field="procuration_representant" accept=".pdf,image/*" required currentFile={formData.doc_procuration_representant_file||null} currentPreview={formData.doc_procuration_representant_preview||""} onFileChange={(field,file,preview)=>updateFormData({doc_procuration_representant_file:file,doc_procuration_representant_preview:preview})}/>}
  </CardContent></Card>}
  {active&&<Card><CardHeader><CardTitle>Coordonnées du représentant</CardTitle></CardHeader><CardContent className="grid grid-cols-1 min-[420px]:grid-cols-2 gap-4"><CountryPhoneInput label="Téléphone *" required countryCode={formData.representant_telephone_indicatif||undefined} localValue={formData.representant_telephone_local||""} onChange={v=>updateFormData({representant_telephone_indicatif:v.callingCode,representant_telephone_local:v.localValue,representant_telephone:v.internationalValue})}/><CountryPhoneInput label="WhatsApp" countryCode={formData.representant_whatsapp_indicatif||undefined} localValue={formData.representant_whatsapp_local||""} onChange={v=>updateFormData({representant_whatsapp_indicatif:v.callingCode,representant_whatsapp_local:v.localValue,representant_whatsapp:v.internationalValue})}/><div><Label>Email</Label><Input type="email" value={formData.representant_email||""} onChange={e=>updateFormData({representant_email:e.target.value})}/></div><div className="md:col-span-2"><Label>Adresse</Label><Input value={formData.representant_adresse||""} onChange={e=>updateFormData({representant_adresse:e.target.value})}/></div></CardContent></Card>}
 </div>
};