-- Configuration PI-SPI accessible uniquement aux utilisateurs autorisés à gérer les finances.
-- Les clés et certificats privés restent dans les secrets Supabase, jamais dans la table.

create or replace function public.pipsi_get_gateway_config()
returns table(merchant_id text,api_base_url text,mtls_certificate_storage_path text,enabled boolean,
              api_key_secret_name text,mtls_certificate_secret_name text,mtls_private_key_secret_name text)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null or not public.finance_can_manage() then
    raise exception 'Permission insuffisante pour consulter la configuration PI-SPI.' using errcode='42501';
  end if;
  return query
    select c.merchant_id,c.api_base_url,c.mtls_certificate_storage_path,c.enabled,
           c.api_key_secret_name,c.mtls_certificate_secret_name,c.mtls_private_key_secret_name
    from public.pipsi_gateway_config c where c.id=true;
end;
$$;

create or replace function public.pipsi_update_gateway_config(
  p_merchant_id text,
  p_api_base_url text,
  p_mtls_certificate_storage_path text,
  p_enabled boolean default false
)
returns jsonb
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null or not public.finance_can_manage() then
    raise exception 'Permission insuffisante pour modifier la configuration PI-SPI.' using errcode='42501';
  end if;
  if coalesce(p_enabled,false) and (
    coalesce(trim(p_merchant_id),'')='' or
    coalesce(trim(p_api_base_url),'')='' or
    coalesce(trim(p_mtls_certificate_storage_path),'')=''
  ) then
    raise exception 'Le marchand, l’URL de la passerelle et le certificat mTLS doivent être renseignés avant activation.';
  end if;
  insert into public.pipsi_gateway_config(
    id,merchant_id,api_base_url,mtls_certificate_storage_path,enabled,updated_at,updated_by
  ) values (
    true,nullif(trim(p_merchant_id),''),nullif(trim(p_api_base_url),''),
    nullif(trim(p_mtls_certificate_storage_path),''),coalesce(p_enabled,false),now(),auth.uid()
  )
  on conflict(id) do update set
    merchant_id=excluded.merchant_id,
    api_base_url=excluded.api_base_url,
    mtls_certificate_storage_path=excluded.mtls_certificate_storage_path,
    enabled=excluded.enabled,
    updated_at=now(),
    updated_by=auth.uid();
  return jsonb_build_object('saved',true,'enabled',coalesce(p_enabled,false));
end;
$$;

revoke all on function public.pipsi_get_gateway_config() from public,anon;
revoke all on function public.pipsi_update_gateway_config(text,text,text,boolean) from public,anon;
grant execute on function public.pipsi_get_gateway_config() to authenticated;
grant execute on function public.pipsi_update_gateway_config(text,text,text,boolean) to authenticated;
