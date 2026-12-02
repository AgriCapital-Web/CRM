create or replace function public.workspace_sync_job_assignment_role()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_role_code text;
  v_user_id uuid;
  v_primary_role text;
begin
  if new.effective_to is not null then return new; end if;
  if auth.uid() is not null and new.assigned_by_profile_id is distinct from public.internal_current_profile_id() then
    raise exception 'Affectation non autorisée.';
  end if;
  select jd.role_code into v_role_code from public.workspace_job_descriptions jd where jd.id=new.job_description_id;
  if v_role_code is null then return new; end if;
  select p.user_id into v_user_id from public.profiles p where p.id=new.profile_id;
  if v_user_id is null then return new; end if;
  select ur.role into v_primary_role from public.user_roles ur
  where ur.user_id=v_user_id and ur.is_primary is true order by ur.created_at desc limit 1;
  if v_primary_role is null or v_primary_role not in ('pdg','associe_actionnaire') then
    update public.user_roles set is_primary=false where user_id=v_user_id and is_primary is true;
    insert into public.user_roles(user_id,role,is_primary) values(v_user_id,v_role_code,true)
    on conflict(user_id,role) do update set is_primary=true;
  else
    insert into public.user_roles(user_id,role,is_primary) values(v_user_id,v_role_code,false)
    on conflict(user_id,role) do nothing;
  end if;
  return new;
end;
$function$;
drop trigger if exists workspace_job_assignment_sync_role on public.workspace_job_assignments;
create trigger workspace_job_assignment_sync_role
after insert or update of job_description_id, profile_id on public.workspace_job_assignments
for each row execute function public.workspace_sync_job_assignment_role();
revoke all on function public.workspace_sync_job_assignment_role() from public;
revoke all on function public.workspace_sync_job_assignment_role() from anon;
revoke all on function public.workspace_sync_job_assignment_role() from authenticated;
