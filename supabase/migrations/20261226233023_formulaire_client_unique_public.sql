-- Formulaire client unique : le chemin /client (sans connexion) utilise le même formulaire que /nouvelle-acquisition.
-- Lecture anonyme du catalogue actif nécessaire au formulaire (aucune colonne de commission n'existe dans ces tables).
grant select on public.offres, public.offre_formulaire_etapes, public.offre_formulaire_documents, public.offre_formulaire_contrats to anon;

drop policy if exists anon_read_active_offres on public.offres;
create policy anon_read_active_offres on public.offres for select to anon using (actif = true);
drop policy if exists anon_read_offre_formulaire_etapes on public.offre_formulaire_etapes;
create policy anon_read_offre_formulaire_etapes on public.offre_formulaire_etapes for select to anon
  using (actif = true and exists (select 1 from public.offres o where o.id = offre_id and o.actif = true));
drop policy if exists anon_read_offre_formulaire_documents on public.offre_formulaire_documents;
create policy anon_read_offre_formulaire_documents on public.offre_formulaire_documents for select to anon
  using (actif = true and exists (select 1 from public.offres o where o.id = offre_id and o.actif = true));
drop policy if exists anon_read_offre_formulaire_contrats on public.offre_formulaire_contrats;
create policy anon_read_offre_formulaire_contrats on public.offre_formulaire_contrats for select to anon
  using (actif = true and exists (select 1 from public.offres o where o.id = offre_id and o.actif = true));

