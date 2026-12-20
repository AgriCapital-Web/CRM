-- Phase 2 Drive folders and Phase 4 contract workflow hardening.
alter table public.workspace_documents
  add column if not exists folder_path text not null default '';

create index if not exists workspace_documents_folder_updated_idx
  on public.workspace_documents(folder_path, updated_at desc);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('contracts','contracts',false,52428800,array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public = false, file_size_limit = 52428800, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "contract owner uploads private contract files" on storage.objects;
create policy "contract owner uploads private contract files"
on storage.objects for insert to authenticated
with check (bucket_id='contracts' and (storage.foldername(name))[1]=auth.uid()::text);

drop policy if exists "contract owner reads private contract files" on storage.objects;
create policy "contract owner reads private contract files"
on storage.objects for select to authenticated
using (bucket_id='contracts' and (storage.foldername(name))[1]=auth.uid()::text);

drop policy if exists "contract owner updates private contract files" on storage.objects;
create policy "contract owner updates private contract files"
on storage.objects for update to authenticated
using (bucket_id='contracts' and (storage.foldername(name))[1]=auth.uid()::text)
with check (bucket_id='contracts' and (storage.foldername(name))[1]=auth.uid()::text);

drop policy if exists "contract owner deletes private contract files" on storage.objects;
create policy "contract owner deletes private contract files"
on storage.objects for delete to authenticated
using (bucket_id='contracts' and (storage.foldername(name))[1]=auth.uid()::text);

create or replace function private.submit_contract_for_approval(p_contract_id uuid,p_steps jsonb)
returns jsonb language plpgsql security invoker
set search_path = pg_catalog, public, private
as $$
declare
  v_contract public.contract_records%rowtype;
  v_count integer;
  v_now timestamptz := now();
begin
  if p_contract_id is null or jsonb_typeof(p_steps) <> 'array' then
    raise exception 'Dossier et étapes requis';
  end if;
  v_count := jsonb_array_length(p_steps);
  if v_count < 1 or v_count > 4 then raise exception 'Le circuit doit comporter entre une et quatre étapes'; end if;
  if exists (
    select 1 from jsonb_to_recordset(p_steps) as step(step_order integer,department text,required_permission text)
    where step.step_order is null or step.step_order < 1 or nullif(btrim(step.required_permission),'') is null
  ) then raise exception 'Étape de validation invalide'; end if;
  if (select count(distinct step_order) from jsonb_to_recordset(p_steps) as step(step_order integer)) <> v_count then
    raise exception 'Ordre des étapes dupliqué';
  end if;
  select * into v_contract from public.contract_records where id=p_contract_id for update;
  if not found then raise exception 'Dossier contractuel introuvable'; end if;
  if v_contract.status <> 'draft' then raise exception 'Seul un brouillon peut être soumis'; end if;
  if nullif(v_contract.template_key,'') is null or nullif(v_contract.template_version,'') is null then raise exception 'Modèle officiel et version requis'; end if;
  if nullif(v_contract.generated_document_path,'') is null then raise exception 'Le PDF contractuel final doit être joint avant soumission'; end if;
  if v_contract.intake_mode='online' and nullif(v_contract.signature_path,'') is null then raise exception 'La signature du demandeur est obligatoire'; end if;
  if v_contract.intake_mode='paper_scan' and coalesce(array_length(v_contract.source_scan_paths,1),0)=0 then raise exception 'Ajoutez au moins une page du contrat signé'; end if;
  insert into public.contract_approvals(contract_id,step_order,department,required_permission,status)
  select p_contract_id,step.step_order,step.department,step.required_permission,'pending'
  from jsonb_to_recordset(p_steps) as step(step_order integer,department text,required_permission text)
  order by step.step_order;
  update public.contract_records set status='submitted',submitted_at=v_now,updated_at=v_now where id=p_contract_id;
  return jsonb_build_object('success',true,'status','submitted','approval_steps',v_count);
end;
$$;
revoke all on function private.submit_contract_for_approval(uuid,jsonb) from public,anon,authenticated;
grant execute on function private.submit_contract_for_approval(uuid,jsonb) to service_role;

create or replace function private.finalize_contract_approval(p_contract_id uuid,p_actor_id uuid,p_decision text,p_comment text default null)
returns jsonb language plpgsql security invoker
set search_path = pg_catalog, public, private
as $$
declare
  v_contract public.contract_records%rowtype;
  v_approval public.contract_approvals%rowtype;
  v_has_pending boolean;
  v_now timestamptz := now();
  v_status text;
  v_verification_code text;
begin
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_actor_id is null then raise exception 'Acteur requis'; end if;
  if p_decision='reject' and nullif(btrim(coalesce(p_comment,'')),'') is null then raise exception 'Le motif du refus est obligatoire'; end if;
  select * into v_contract from public.contract_records where id=p_contract_id for update;
  if not found then raise exception 'Dossier contractuel introuvable'; end if;
  if v_contract.status not in ('submitted','in_review') then raise exception 'Ce dossier n''est pas en attente de validation'; end if;
  select * into v_approval from public.contract_approvals
  where contract_id=p_contract_id and status='pending' order by step_order asc limit 1 for update;
  if not found then raise exception 'Aucune étape de validation en attente'; end if;
  update public.contract_approvals
  set status=case when p_decision='approve' then 'approved' else 'rejected' end,
      acted_by=p_actor_id,acted_at=v_now,
      comment=nullif(left(btrim(coalesce(p_comment,'')),2000),'')
  where id=v_approval.id and status='pending';
  if not found then raise exception 'Cette étape a déjà été traitée'; end if;
  if p_decision='reject' then
    v_status:='rejected';
    update public.contract_records set status=v_status,rejected_at=v_now,rejected_by=p_actor_id,
      rejection_reason=left(btrim(p_comment),2000),updated_at=v_now where id=p_contract_id;
    return jsonb_build_object('success',true,'status',v_status,'awaiting_next_step',false);
  end if;
  select exists(select 1 from public.contract_approvals where contract_id=p_contract_id and status='pending') into v_has_pending;
  if v_has_pending then
    v_status:='in_review';
    update public.contract_records set status=v_status,updated_at=v_now where id=p_contract_id;
  else
    if nullif(v_contract.generated_document_path,'') is null then raise exception 'Le PDF contractuel final est absent'; end if;
    v_status:='approved';
    v_verification_code:=coalesce(v_contract.verification_code,upper(substr(replace(gen_random_uuid()::text,'-',''),1,16)));
    update public.contract_records set status=v_status,approved_at=v_now,approved_by=p_actor_id,
      validated_document_path=generated_document_path,verification_code=v_verification_code,updated_at=v_now
    where id=p_contract_id;
  end if;
  return jsonb_build_object('success',true,'status',v_status,'awaiting_next_step',v_has_pending,
    'verification_code',case when v_status='approved' then v_verification_code else null end);
end;
$$;
revoke all on function private.finalize_contract_approval(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function private.finalize_contract_approval(uuid,uuid,text,text) to service_role;
