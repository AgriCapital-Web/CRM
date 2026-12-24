create or replace function private.finance_expense_approval_route(p_requester_profile_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_route jsonb := '[]'::jsonb;
  v_current_profile_id uuid := p_requester_profile_id;
  v_current_user_id uuid;
  v_current_role_code text;
  v_current_department text;
  v_current_team_id uuid;
  v_current_region_id uuid;
  v_current_district_id uuid;
  v_current_level integer;
  v_expected_role text;
  v_manager_profile_id uuid;
  v_manager_user_id uuid;
  v_manager_role_code text;
  v_manager_role_label text;
  v_manager_department text;
  v_manager_team_id uuid;
  v_manager_region_id uuid;
  v_manager_district_id uuid;
  v_seen uuid[] := array[p_requester_profile_id];
  v_step smallint := 0;
  v_pdg_profile_id uuid;
  v_pdg_user_id uuid;
  v_pdg_label text;
  v_scope jsonb;
begin
  select p.user_id,p.departement,p.equipe_id,p.region_id,p.district_id,ur.role,ar.niveau
    into v_current_user_id,v_current_department,v_current_team_id,v_current_region_id,
         v_current_district_id,v_current_role_code,v_current_level
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id=p.user_id
    order by ur0.is_primary desc,ur0.created_at desc
    limit 1
  ) ur on true
  left join public.app_roles ar on ar.code=ur.role
  where p.id=p_requester_profile_id and p.actif is true;

  if v_current_user_id is null then
    raise exception 'Le profil actif du demandeur est introuvable.';
  end if;

  -- The PDG keeps global authority; a PDG's own submission goes straight to accounting.
  if exists(select 1 from public.user_roles ur where ur.user_id=v_current_user_id and ur.role='pdg') then
    v_current_role_code := 'pdg';
    v_current_level := 1;
  end if;

  for v_step in 1..12 loop
    v_manager_profile_id := null;
    v_manager_user_id := null;
    v_manager_role_code := null;
    v_manager_role_label := null;
    v_manager_department := null;
    v_manager_team_id := null;
    v_manager_region_id := null;
    v_manager_district_id := null;
    v_expected_role := null;

    -- Prefer an explicitly assigned reporting line when one exists.
    select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
      into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
           v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
    from public.workspace_reporting_lines l
    join public.profiles m on m.id=l.manager_profile_id and m.actif is true
    join public.user_roles ur on ur.user_id=m.user_id
    join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
    where l.profile_id=v_current_profile_id
      and l.valid_from<=current_date
      and (l.valid_to is null or l.valid_to>=current_date)
      and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
      and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
      and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
    order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
    limit 1;

    -- Team manager/supervisor references are authoritative, including secondary roles.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.profiles current_p
      join public.equipes e on e.id=current_p.equipe_id
      join public.profiles m on (
        m.id=e.responsable_id or m.user_id=e.responsable_id
        or m.id=e.superviseur_id or m.user_id=e.superviseur_id
      ) and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      where current_p.id=v_current_profile_id
        and m.id<>current_p.id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    -- Use the assigned job description's reporting role, then the published role template.
    if v_manager_profile_id is null then
      select coalesce(
        (select jd.reports_to_role
         from public.workspace_job_assignments ja
         join public.workspace_job_descriptions jd on jd.id=ja.job_description_id
         where ja.profile_id=v_current_profile_id and ja.effective_to is null
         order by ja.effective_from desc,ja.created_at desc limit 1),
        (select jd.reports_to_role from public.workspace_job_descriptions jd
         where jd.role_code=v_current_role_code and jd.status='published'
         order by jd.created_at desc limit 1)
      ) into v_expected_role;

      if v_expected_role is not null and v_expected_role not in ('pdg','dg') then
        select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
          into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
               v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
        from public.profiles current_p
        join public.profiles m on m.actif is true and m.id<>current_p.id
        join public.user_roles ur on ur.user_id=m.user_id and ur.role=v_expected_role
        join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
        where current_p.id=v_current_profile_id
          and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
          and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
          and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
          and (
            ar.niveau_couverture='global'
            or (ar.niveau_couverture='departement' and coalesce(m.departement,'')=coalesce(current_p.departement,''))
            or (ar.niveau_couverture='district' and current_p.district_id is not null and m.district_id=current_p.district_id)
            or (ar.niveau_couverture='region' and current_p.region_id is not null and m.region_id=current_p.region_id)
            or (current_p.equipe_id is not null and m.equipe_id=current_p.equipe_id)
          )
        order by
          case
            when current_p.equipe_id is not null and m.equipe_id=current_p.equipe_id then 0
            when current_p.district_id is not null and m.district_id=current_p.district_id then 1
            when current_p.region_id is not null and m.region_id=current_p.region_id then 2
            else 3
          end,
          ar.niveau desc,ur.is_primary desc,ur.created_at desc
        limit 1;
      end if;
    end if;

    -- Last fallback: the existing organization chart, which already resolves team/zone scope.
    -- Manager role selection still considers every role assigned to that profile.
    if v_manager_profile_id is null then
      select m.id,m.user_id,ur.role,ar.nom,m.departement,m.equipe_id,m.region_id,m.district_id
        into v_manager_profile_id,v_manager_user_id,v_manager_role_code,v_manager_role_label,
             v_manager_department,v_manager_team_id,v_manager_region_id,v_manager_district_id
      from public.v_workspace_organization_chart c
      join public.profiles m on m.id=c.manager_profile_id and m.actif is true
      join public.user_roles ur on ur.user_id=m.user_id
      join public.app_roles ar on ar.code=ur.role and ar.actif is true and ar.niveau between 2 and 6
      where c.profile_id=v_current_profile_id
        and ur.role not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
        and not exists(select 1 from public.user_roles dg_role where dg_role.user_id=m.user_id and dg_role.role='dg')
        and private.crm_user_has_role_permission(m.user_id,'finance.approve_expenses')
      order by ar.niveau desc,ur.is_primary desc,ur.created_at desc
      limit 1;
    end if;

    exit when v_manager_profile_id is null
      or v_manager_profile_id=any(v_seen)
      or v_manager_user_id is null;

    v_scope := jsonb_build_object(
      'department',v_current_department,
      'team_id',v_current_team_id,
      'region_id',v_current_region_id,
      'district_id',v_current_district_id,
      'manager_department',v_manager_department,
      'manager_team_id',v_manager_team_id,
      'manager_region_id',v_manager_region_id,
      'manager_district_id',v_manager_district_id
    );

    v_route := v_route || jsonb_build_array(jsonb_build_object(
      'stage',jsonb_array_length(v_route)+1,
      'cycle',1,
      'step_type','hierarchy',
      'assigned_approver_profile_id',v_manager_profile_id,
      'assigned_approver_user_id',v_manager_user_id,
      'role_code',v_manager_role_code,
      'step_label',coalesce(v_manager_role_label,v_manager_role_code),
      'department',coalesce(v_manager_department,v_current_department),
      'scope_snapshot',v_scope
    ));

    v_seen := array_append(v_seen,v_manager_profile_id);
    v_current_profile_id := v_manager_profile_id;
    v_current_user_id := v_manager_user_id;
    v_current_role_code := v_manager_role_code;
    select p.departement,p.equipe_id,p.region_id,p.district_id,ar.niveau
      into v_current_department,v_current_team_id,v_current_region_id,v_current_district_id,v_current_level
    from public.profiles p
    join public.app_roles ar on ar.code=v_current_role_code
    where p.id=v_current_profile_id;
  end loop;

  -- If the operational chain ends at a vacant post or at the DG, the PDG is the
  -- final executive approver. The DG is deliberately never inserted as an approver.
  if not exists(select 1 from public.user_roles ur where ur.user_id=(select p.user_id from public.profiles p where p.id=p_requester_profile_id) and ur.role='pdg')
     and (jsonb_array_length(v_route)=0 or coalesce(v_current_level,99)>3) then
    select p.id,p.user_id,coalesce(ar.nom,'PDG')
      into v_pdg_profile_id,v_pdg_user_id,v_pdg_label
    from public.profiles p
    join public.user_roles ur on ur.user_id=p.user_id and ur.role='pdg'
    left join public.app_roles ar on ar.code='pdg'
    where p.actif is true
    order by ur.is_primary desc,p.created_at
    limit 1;

    if v_pdg_profile_id is not null and not (v_pdg_profile_id=any(v_seen)) then
      v_route := v_route || jsonb_build_array(jsonb_build_object(
        'stage',jsonb_array_length(v_route)+1,
        'cycle',1,
        'step_type','hierarchy',
        'assigned_approver_profile_id',v_pdg_profile_id,
        'assigned_approver_user_id',v_pdg_user_id,
        'role_code','pdg',
        'step_label',v_pdg_label,
        'department','Direction générale',
        'scope_snapshot',jsonb_build_object('scope','global')
      ));
    end if;
  end if;

  v_route := v_route || jsonb_build_array(jsonb_build_object(
    'stage',jsonb_array_length(v_route)+1,
    'cycle',1,
    'step_type','accounting',
    'assigned_approver_profile_id',null,
    'assigned_approver_user_id',null,
    'role_code','accounting',
    'step_label','Traitement comptable',
    'department','Finance & contrôle',
    'scope_snapshot',jsonb_build_object('scope','finance')
  ));

  return v_route;
end;
$function$;;

create or replace function private.finance_user_can_read_expense_request(p_request_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select auth.uid() is not null and exists(
    select 1 from public.finance_expense_requests r
    where r.id=p_request_id
      and (
        r.requester_user_id=auth.uid()
        or r.current_approver_user_id=auth.uid()
        or private.crm_is_global_admin(auth.uid())
        or private.crm_user_has_role_permission(auth.uid(),'finance.expenses')
        or private.crm_user_has_role_permission(auth.uid(),'finance.manage_accounting')
        or private.crm_user_has_role_permission(auth.uid(),'finance.manage')
        or exists(
          select 1 from public.finance_expense_request_approvals a
          where a.request_id=r.id
            and (a.assigned_approver_user_id=auth.uid() or a.approver_user_id=auth.uid())
        )
      )
  );
$function$;

revoke all on function private.finance_user_can_read_expense_request(uuid) from public,anon,authenticated;
grant execute on function private.finance_user_can_read_expense_request(uuid) to authenticated;

drop policy if exists "finance expense requests read by workflow and accounting scope" on public.finance_expense_requests;
create policy "finance expense requests read by workflow and accounting scope"
on public.finance_expense_requests for select to authenticated
using (private.finance_user_can_read_expense_request(id));

drop policy if exists "finance expense approvals read by workflow and accounting scope" on public.finance_expense_request_approvals;
create policy "finance expense approvals read by workflow and accounting scope"
on public.finance_expense_request_approvals for select to authenticated
using (private.finance_user_can_read_expense_request(request_id));
