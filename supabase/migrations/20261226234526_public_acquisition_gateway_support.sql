-- Passerelle publique (/client) : compte technique interne, finalisation des pièces et du contrat.
create table if not exists public.public_intake_system_user (
  singleton boolean primary key default true check (singleton),
  user_id uuid not null,
  created_at timestamptz not null default now()
);
alter table public.public_intake_system_user enable row level security;
revoke all on public.public_intake_system_user from anon, authenticated;
grant select, insert, update on public.public_intake_system_user to service_role;

create or replace function public.crm_user_has_app_permission(_user_id uuid, _required_code text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.crm_user_has_role_permission(_user_id, _required_code)
      or (_required_code = 'clients.create'
          and exists (select 1 from public.public_intake_system_user s where s.user_id = _user_id));
$$;

create or replace function public.finalize_public_acquisition(p_client_id uuid, p_files jsonb, p_contract_id uuid, p_system_user uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_client public.clients%rowtype;
  v_rep_id uuid;
  v_file jsonb; v_key text;
  v_linked boolean := false;
  v_item record;
begin
  select * into v_client from public.clients where id = p_client_id and metadata->>'source' = 'client_public_path';
  if not found then raise exception 'Client introuvable'; end if;
  select id into v_rep_id from public.client_cotitulaires_mandataires where client_id = p_client_id and actif order by created_at desc limit 1;

  for v_key, v_file in select * from jsonb_each(coalesce(p_files,'{}'::jsonb)) loop
    continue when v_file->>'path' is null;
    if v_key = 'photo_profil' then
      update public.clients set photo_profil_url = v_file->>'path' where id = p_client_id;
    elsif v_key = 'photo_piece_recto' then
      update public.clients set fichier_piece_recto_url = v_file->>'path' where id = p_client_id;
    elsif v_key = 'photo_piece_verso' then
      update public.clients set fichier_piece_verso_url = v_file->>'path' where id = p_client_id;
    elsif v_key = 'representant_photo_profil' and v_rep_id is not null then
      update public.client_cotitulaires_mandataires set photo_profil_url = v_file->>'path' where id = v_rep_id;
    elsif v_key = 'representant_piece_recto' and v_rep_id is not null then
      update public.client_cotitulaires_mandataires set piece_recto_url = v_file->>'path' where id = v_rep_id;
    elsif v_key = 'representant_piece_verso' and v_rep_id is not null then
      update public.client_cotitulaires_mandataires set piece_verso_url = v_file->>'path' where id = v_rep_id;
    elsif v_key = 'procuration_representant' and v_rep_id is not null then
      update public.client_cotitulaires_mandataires set procuration_url = v_file->>'path' where id = v_rep_id;
    else
      continue;
    end if;
    insert into public.documents_acquisition (client_id, type_document, code_document, categorie, obligatoire, fichier_url, statut, metadata)
    values (p_client_id,
      case v_key when 'photo_profil' then 'client_photo_profil' when 'photo_piece_recto' then 'client_piece_recto' when 'photo_piece_verso' then 'client_piece_verso' else v_key end,
      case v_key when 'photo_profil' then 'client_photo_profil' when 'photo_piece_recto' then 'client_piece_recto' when 'photo_piece_verso' then 'client_piece_verso' else v_key end,
      case when v_key like 'representant_%' or v_key = 'procuration_representant' then 'representant' else 'identite' end,
      true, v_file->>'path', 'en_attente',
      jsonb_build_object('offre_id', v_client.offre_id, 'storage_bucket', v_file->>'bucket', 'source', 'client_public_path'));
  end loop;

  if p_contract_id is not null then
    update public.contract_records set
      client_id = p_client_id, intake_mode = 'online', updated_at = now(),
      subject_name = coalesce(v_client.nom_complet, subject_name),
      metadata = coalesce(metadata,'{}'::jsonb) || jsonb_build_object('linked_signature_mode','online','linked_to_client_at', now(), 'context_source','public_client_form')
    where id = p_contract_id and status = 'draft' and client_id is null and owner_auth_user_id = p_system_user;
    v_linked := found;
    for v_item in select type_contrat from public.offre_formulaire_contrats where offre_id = v_client.offre_id and actif loop
      if v_item.type_contrat = 'contrat_acquisition_client' then
        update public.clients set contrat_acquisition_statut = 'a_preparer' where id = p_client_id;
      else
        update public.clients set contrat_accompagnement_statut = 'a_preparer' where id = p_client_id;
      end if;
    end loop;
  end if;
  return jsonb_build_object('client_id', p_client_id, 'contract_linked', v_linked);
end $$;
revoke all on function public.finalize_public_acquisition(uuid, jsonb, uuid, uuid) from public, anon, authenticated;
grant execute on function public.finalize_public_acquisition(uuid, jsonb, uuid, uuid) to service_role;

revoke execute on function public.submit_public_acquisition(jsonb) from anon, authenticated;
