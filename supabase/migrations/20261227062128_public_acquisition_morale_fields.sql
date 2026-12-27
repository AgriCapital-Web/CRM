-- Ajout des informations personne morale (sigle, date de création, habilitation, co-représentant).
-- Création du dossier depuis /client (même formulaire que /nouvelle-acquisition, sans connexion).
create or replace function public.submit_public_acquisition(p_form jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_offre public.offres%rowtype;
  v_formula jsonb;
  v_ha numeric := coalesce(nullif(p_form->>'superficie_prevue','')::numeric, 0);
  v_external boolean;
  v_payload jsonb;
  v_ref jsonb;
  v_res jsonb;
  v_client_id uuid;
begin
  if p_form is null or jsonb_typeof(p_form) <> 'object' then raise exception 'Données invalides'; end if;
  select * into v_offre from public.offres where id = nullif(p_form->>'offre_id','')::uuid and actif = true;
  if not found then raise exception 'L’offre sélectionnée est introuvable ou inactive.'; end if;
  select value into v_formula from jsonb_array_elements(case when jsonb_typeof(v_offre.formules_configuration)='array' then v_offre.formules_configuration else '[]'::jsonb end) f(value)
    where value->>'code' = p_form->>'formule_code' limit 1;
  if v_formula is null then raise exception 'Choisissez une formule configurée pour cette offre.'; end if;
  if v_ha <= 0 or v_ha > 100000 then raise exception 'La superficie est obligatoire.'; end if;
  v_external := not coalesce(v_offre.necessite_foncier_client,false);

  v_payload := (p_form - 'representant') || jsonb_build_object(
    'type_client', case when v_external then 'sans_terre' else 'avec_terre' end,
    'telephone', coalesce(nullif(p_form->>'telephone',''), p_form->>'telephone_local'));
  v_ref := jsonb_build_object(
    'enabled', coalesce((p_form->>'has_referrer')::boolean,false),
    'name', nullif(trim(concat_ws(' ', p_form->>'referrer_nom', p_form->>'referrer_prenoms')),''),
    'identifier', p_form->>'referrer_identifier_snapshot');

  v_res := public.submit_public_client_intake(v_payload, coalesce(p_form->>'commercial_contact',''), v_ref, coalesce(p_form->'representant','{}'::jsonb));
  v_client_id := (v_res->>'client_id')::uuid;

  update public.clients set
    offre_id = v_offre.id, formule_code = v_formula->>'code', formule_nom = coalesce(v_formula->>'nom', v_formula->>'code'),
    famille_offre = v_offre.famille_offre, parcours_code = coalesce(v_offre.parcours_code, v_offre.code),
    type_client_foncier = case when v_external then 'EXT' else 'OWN' end,
    superficie_ha = v_ha, total_hectares = v_ha, mode_paiement = 'echeancier',
    metadata = coalesce(metadata,'{}'::jsonb) || jsonb_build_object('surface_contractuelle_ha', v_ha, 'source', 'client_public_path', 'signature_a_finaliser', true,
      'morale', jsonb_strip_nulls(jsonb_build_object(
        'sigle', nullif(p_form->>'sigle',''), 'date_creation', nullif(p_form->>'date_creation',''),
        'habilitation_type', nullif(p_form->>'habilitation_type',''), 'habilitation_reference', nullif(p_form->>'habilitation_reference',''),
        'co_representant', case when coalesce(p_form->>'co_representant_nom','') <> '' then jsonb_build_object(
          'nom', p_form->>'co_representant_nom', 'prenoms', nullif(p_form->>'co_representant_prenoms',''),
          'qualite', nullif(p_form->>'co_representant_qualite',''), 'telephone', nullif(p_form->>'co_representant_telephone','')) end)))
  where id = v_client_id;

  return v_res || jsonb_build_object('offre_id', v_offre.id);
end $$;
revoke all on function public.submit_public_acquisition(jsonb) from public, anon, authenticated;
grant execute on function public.submit_public_acquisition(jsonb) to service_role;
