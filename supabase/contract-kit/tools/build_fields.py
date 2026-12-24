"""Recalcule fields.json à partir des PDF vierges. À relancer après CHAQUE modification d'un modèle :
   python tools/build_fields.py"""
import json, pdfplumber, os
from extract import scan
ROOT=os.path.join(os.path.dirname(__file__),'..')
HEAD='numero date.d date.m date.y1 conseiller '
ID='nom naissance.d naissance.m naissance.y lieuNaissance nationalite piece '+' '.join('c:matrimonial='+x for x in ['Célibataire','Marié(e)','Concubinage','Fiancé(e)','Divorcé(e)','Veuf(ve)'])+' telephone adresse email '
END='faitA faitLe.d faitLe.m faitLe.y1'
PRESTA='numero date.d date.m date.y1 zone nom naissance lieuNaissance nationalite piece telephone email adresse rccm '
SPEC={
'Acquisition_Personne_Physique':HEAD+ID+'c:promotion promotion superficie domaineAC c:foncier=client c:foncier=agricapital region departement village sousPrefecture gps statutFoncier '+END,
'Acquisition_Personne_Morale':HEAD+'denomination sigle '+' '.join('c:forme='+x for x in ['SARL','SAS','Association','Fondation','Religieuse','Groupement','Autre'])+' rccm creeLe adresse telephone email representant qualite naissance lieuNaissance piece telephoneRep coRepresentant coQualite coPiece coTelephone mandataireNom c:habilitation=statuts c:habilitation=pv c:habilitation=procuration c:promotion promotion superficie domaineAC c:foncier=client c:foncier=agricapital region departement village sousPrefecture gps statutFoncier '+END,
'Accompagnement_PalmTerroir':HEAD+ID+'c:formule=Essentielle c:formule=Flexible c:promotion promotion superficie region departement sousPrefecture village gps '+END,
'Convention_Mise_en_Valeur_Agricole':'numero1 numero2 numero3 date.d date.m date.y1 conseiller c:typeProprietaire=physique c:typeProprietaire=famille c:typeProprietaire=morale nom representant qualite naissance.d naissance.m naissance.y lieuNaissance piece telephone adresse coTitulaire coLien superficie c:statut=Coutumier c:statut=Certifié c:statut=Titré c:statut=Autre village sousPrefecture departement limiteNord limiteSud limiteEst limiteOuest gps portionProprietaire portionAgriCapital cautionHa cautionMontant cautionLettres '+END,
'Fiche_Procuration':HEAD+'c:typeMandant=physique c:typeMandant=morale nom representant qualite naissance lieuNaissance piece telephone email adresse mandataire.nom mandataire.naissance mandataire.lieuNaissance mandataire.piece mandataire.telephone mandataire.email mandataire.adresse '+' '.join('c:mandataire.lien='+x for x in ['Conjoint','Enfant','Parent','Frère/Sœur','Autre'])+' c:dossier=acquisition c:dossier=accompagnement c:dossier=convention numeroContrat '+' '.join('c:pouvoirs='+x for x in ['paiements','signer','notifications','reception','visites','autre'])+' pouvoirAutre c:duree=dossier c:duree=date dureeFin.d dureeFin.m dureeFin.y '+END,
'Prestation_Commerciale':PRESTA+'zoneIntervention objectif dateDebut '+END,
'Prestation_Technique':PRESTA+'zoneIntervention objectif dateDebut '+END,
'Prestation_Mobilisation_Fonciere':PRESTA+'zoneIntervention objectif dateDebut '+END,
}
out={}
for name,spec in SPEC.items():
    path=os.path.join(ROOT,'templates/pdf',name+'.pdf')
    blanks=scan(path); keys=spec.split()
    assert len(blanks)==len(keys),(name,len(blanks),len(keys))
    f=[]
    for b,k in zip(blanks,keys):
        box=k.startswith('c:'); k=k[2:] if box else k
        assert box==(b['k']=='c'),(name,k,b)
        if k!='_': f.append(dict(key=k,type='check' if box else 'text',page=b['p'],x=b['x'],y=b['y'],w=b['w'],size=b['s']))
    sig={}; photo=None
    with pdfplumber.open(path) as pdf:
        for pi,pg in enumerate(pdf.pages):
            H=float(pg.height)
            for t in pg.find_tables():
                rows=t.extract()
                for ri,(row,r) in enumerate(zip(rows,t.rows)):
                    joined=' '.join(c or '' for c in row)
                    if pi==0 and 'Échéance' in joined and ri+1<len(rows):
                        for key,c in zip(['offre','paiementInitial','mensualite','total','echeance'],t.rows[ri+1].cells):
                            f.append(dict(key=key,type='cell',page=pi,x=round(c[0]+2,1),y=round(H-c[3]+3,1),w=round(c[2]-c[0]-4,1),size=9))
                    for text,c in zip(row,r.cells):
                        if not c or not text: continue
                        if pi==0 and photo is None and any(s in text for s in ('Nom et prénoms','Dénomination')):
                            photo=dict(page=pi,x=round(c[2]-55,1),y=round(H-c[1]-68,1),w=52,h=65)
                        for title,key in [('Le Mandant','signataire'),('Le Mandataire','mandataire'),('Le Propriétaire','signataire'),('Co-titulaire / Mandataire','cotitulaire'),('Mobilisateur foncier','mobilisateur'),('Chef de village','chefVillage'),('Témoin n°1','temoin1'),('Témoin n°2','temoin2'),('Président du CVGFR','cvgfr'),('Voisin riverain n°1','voisin1'),('Voisin riverain n°2','voisin2'),('Voisin riverain n°3','voisin3'),('Voisin riverain n°4','voisin4')]:
                            if text.startswith(title) and ('signature' in text.lower()):
                                sig[key]=dict(page=pi,x=round(c[0]+4,1),y=round(H-c[3]+4,1),w=round(c[2]-c[0]-8,1),h=38)
            if name!='Fiche_Procuration' and not name.startswith('Convention'):
                hits=pg.search('Faire précéder')
                for key,h in zip(['signataire','cotitulaire'],sorted(hits,key=lambda h:h['top'])):
                    cx=(pg.search('Faire précéder')and h['x0'])
                    sig[key]=dict(page=pi,x=round(h['x0']+20,1),y=round(H-h['bottom']-44,1),w=150,h=40)
    out[name]=dict(fields=f,signatures=sig,photo=photo)
    print(name,len(f),list(sig),'photo' if photo else 'SANS PHOTO')
json.dump(out,open(os.path.join(ROOT,'supabase/functions/_shared/fields.json'),'w'),ensure_ascii=False,separators=(',',':'))
