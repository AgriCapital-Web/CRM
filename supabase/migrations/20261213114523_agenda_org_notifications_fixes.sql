create or replace view public.v_workspace_organization_chart_with_contacts as
select
  chart.*,
  profiles.email as employee_email,
  profiles.telephone as employee_phone
from public.v_workspace_organization_chart chart
left join public.profiles profiles
  on profiles.id = chart.profile_id;

grant select on public.v_workspace_organization_chart_with_contacts to authenticated;

do $$
declare
  v_job_id bigint;
begin
  select jobid into v_job_id
  from cron.job
  where jobname = 'agricapital-360-workspace-webpush-every-minute'
  limit 1;

  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;
end;
$$;
