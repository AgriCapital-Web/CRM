create or replace function public.submit_contract_for_approval(p_contract_id uuid,p_steps jsonb)
returns jsonb
language sql
security invoker
set search_path = pg_catalog, public, private
as $$ select private.submit_contract_for_approval(p_contract_id,p_steps); $$;
revoke all on function public.submit_contract_for_approval(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.submit_contract_for_approval(uuid,jsonb) to service_role;

create or replace function public.finalize_contract_approval(p_contract_id uuid,p_actor_id uuid,p_decision text,p_comment text default null)
returns jsonb
language sql
security invoker
set search_path = pg_catalog, public, private
as $$ select private.finalize_contract_approval(p_contract_id,p_actor_id,p_decision,p_comment); $$;
revoke all on function public.finalize_contract_approval(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.finalize_contract_approval(uuid,uuid,text,text) to service_role;

create or replace function public.verify_contract_template_seed_secret(p_secret text)
returns boolean
language sql
security invoker
set search_path = pg_catalog, public, private
as $$ select private.verify_contract_template_seed_secret(p_secret); $$;
revoke all on function public.verify_contract_template_seed_secret(text) from public,anon,authenticated;
grant execute on function public.verify_contract_template_seed_secret(text) to service_role;
