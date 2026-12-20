create or replace function private.finalize_contract_approval(
  p_contract_id uuid,
  p_actor_id uuid,
  p_decision text,
  p_comment text default null
)
returns jsonb
language plpgsql
set search_path = pg_catalog, public, private
as $$
declare
  v_contract public.contract_records%rowtype;
  v_approval public.contract_approvals%rowtype;
  v_has_pending boolean;
  v_now timestamptz := now();
  v_status text;
begin
  if p_decision not in ('approve', 'reject') then
    raise exception 'Décision invalide';
  end if;
  if p_actor_id is null then
    raise exception 'Acteur requis';
  end if;
  if p_decision = 'reject' and nullif(btrim(coalesce(p_comment, '')), '') is null then
    raise exception 'Le motif du refus est obligatoire';
  end if;

  select * into v_contract
  from public.contract_records
  where id = p_contract_id
  for update;

  if not found then
    raise exception 'Dossier contractuel introuvable';
  end if;
  if v_contract.status not in ('submitted', 'in_review') then
    raise exception 'Ce dossier n''est pas en attente de validation';
  end if;

  select * into v_approval
  from public.contract_approvals
  where contract_id = p_contract_id and status = 'pending'
  order by step_order asc
  limit 1
  for update;

  if not found then
    raise exception 'Aucune étape de validation en attente';
  end if;

  update public.contract_approvals
  set status = case when p_decision = 'approve' then 'approved' else 'rejected' end,
      acted_by = p_actor_id,
      acted_at = v_now,
      comment = nullif(left(btrim(coalesce(p_comment, '')), 2000), '')
  where id = v_approval.id and status = 'pending';

  if not found then
    raise exception 'Cette étape a déjà été traitée';
  end if;

  if p_decision = 'reject' then
    v_status := 'rejected';
    update public.contract_records
    set status = v_status,
        rejected_at = v_now,
        rejected_by = p_actor_id,
        rejection_reason = left(btrim(p_comment), 2000),
        updated_at = v_now
    where id = p_contract_id;
    return jsonb_build_object('success', true, 'status', v_status, 'awaiting_next_step', false);
  end if;

  select exists (
    select 1 from public.contract_approvals
    where contract_id = p_contract_id and status = 'pending'
  ) into v_has_pending;

  if v_has_pending then
    v_status := 'in_review';
    update public.contract_records
    set status = v_status, updated_at = v_now
    where id = p_contract_id;
  else
    v_status := 'approved';
    update public.contract_records
    set status = v_status,
        approved_at = v_now,
        approved_by = p_actor_id,
        updated_at = v_now
    where id = p_contract_id;
  end if;

  return jsonb_build_object('success', true, 'status', v_status, 'awaiting_next_step', v_has_pending);
end;
$$;

revoke all on function private.finalize_contract_approval(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function private.finalize_contract_approval(uuid, uuid, text, text) to service_role;
