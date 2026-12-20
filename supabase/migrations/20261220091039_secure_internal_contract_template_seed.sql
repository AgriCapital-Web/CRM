do $$
begin
  if not exists (select 1 from vault.secrets where name='contract_template_seed_internal') then
    perform vault.create_secret(
      encode(gen_random_bytes(32),'hex'),
      'contract_template_seed_internal',
      'Internal one-time authorization for importing official AgriCapital contract PDF templates'
    );
  end if;
end $$;

create or replace function private.verify_contract_template_seed_secret(p_secret text)
returns boolean
language sql
security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1
    from vault.decrypted_secrets
    where name='contract_template_seed_internal'
      and decrypted_secret=p_secret
  );
$$;

revoke all on function private.verify_contract_template_seed_secret(text) from public,anon,authenticated;
grant execute on function private.verify_contract_template_seed_secret(text) to service_role;
