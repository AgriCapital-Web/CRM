-- Harmonise le libellé visible sans modifier le code technique historique.
update public.referentiels_systeme
set libelle = 'Rabattage'
where categorie = 'etape_plantation'
  and code = 'defrichage'
  and libelle ilike 'Défrichage';
