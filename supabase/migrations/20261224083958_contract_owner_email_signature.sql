create or replace function public.crm_is_current_user_contract_client(p_contract_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select exists (
    select 1
    from public.contract_records r
    join auth.users u on u.id = auth.uid()
    where r.id = p_contract_id
      and (
        exists (
          select 1 from public.clients c
          where c.id = r.client_id and c.user_id = auth.uid()
        )
        or (
          u.email_confirmed_at is not null
          and nullif(lower(trim(coalesce(r.contract_data->'client_snapshot'->>'email', r.subject_email))), '') = lower(trim(u.email))
        )
      )
  );
$$;

comment on function public.crm_is_current_user_contract_client(uuid)
is 'RLS helper: true only for the linked client account or the verified email of the contract holder snapshot.';
