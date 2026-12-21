create or replace function public.sync_account_request_contract_status()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  next_status text;
begin
  if new.account_request_id is null then
    return new;
  end if;

  next_status := case new.status
    when 'draft' then 'draft'
    when 'submitted' then 'pending_validation'
    when 'in_review' then 'pending_validation'
    when 'approved' then 'validated'
    when 'rejected' then 'rejected'
    when 'cancelled' then 'error'
    when 'archived' then 'validated'
    else 'error'
  end;

  update public.account_requests
     set contract_required = true,
         contract_template_key = coalesce(new.template_key, contract_template_key),
         contract_generation_status = next_status
   where id = new.account_request_id
     and contract_required = true;

  return new;
end;
$$;

drop trigger if exists trg_sync_account_request_contract_status on public.contract_records;
create trigger trg_sync_account_request_contract_status
after insert or update of status, template_key on public.contract_records
for each row
execute function public.sync_account_request_contract_status();

comment on function public.sync_account_request_contract_status() is
'Synchronise le statut du contrat de prestation avec la demande de compte associée, sans exposer de données personnelles.';
