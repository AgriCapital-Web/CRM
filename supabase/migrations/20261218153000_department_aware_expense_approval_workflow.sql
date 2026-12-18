
-- Expense approval workflow: role + scope aware, cycle-safe and auditable.
begin;

insert into public.app_permissions (code,module,action,libelle,description,actif)
values (
  'finance.approve_expenses',
  'finance',
  'approve_expenses',
  'Valider les dépenses de son périmètre',
  'Valider les dépenses transmises par les équipes selon le rôle, la hiérarchie et le périmètre attribués.',
  true
)
on conflict (code) do update
set module=excluded.module, action=excluded.action, libelle=excluded.libelle,
    description=excluded.description, actif=true, updated_at=now();

insert into public.role_permissions(role_code,permission_code)
select ar.code,'finance.approve_expenses'
from public.app_roles ar
where ar.actif is true
  and ar.niveau between 3 and 6
  and ar.code not in ('pdg','dg','associe_actionnaire','comptable','assistant_comptable','controleur_interne')
on conflict do nothing;

alter table public.finance_expense_requests
  add column if not exists department text,
  add column if not exists requester_role_code text,
  add column if not exists requester_team_id uuid,
  add column if not exists requester_region_id uuid,
  add column if not exists requester_district_id uuid,
  add column if not exists current_approver_profile_id uuid,
  add column if not exists current_approver_user_id uuid,
  add column if not exists workflow_cycle smallint not null default 1,
  add column if not exists workflow_step_count smallint not null default 1,
  add column if not exists workflow_snapshot jsonb not null default '[]'::jsonb;

alter table public.finance_expense_request_approvals
  add column if not exists cycle smallint not null default 1,
  add column if not exists step_type text not null default 'hierarchy',
  add column if not exists step_label text,
  add column if not exists assigned_approver_profile_id uuid,
  add column if not exists assigned_approver_user_id uuid,
  add column if not exists department text,
  add column if not exists scope_snapshot jsonb not null default '{}'::jsonb;

alter table public.finance_expense_request_approvals
  drop constraint if exists finance_expense_request_approvals_request_id_stage_key;
alter table public.finance_expense_request_approvals
  drop constraint if exists finance_expense_request_approvals_stage_check;
alter table public.finance_expense_request_approvals
  add constraint finance_expense_request_approvals_stage_check check (stage between 1 and 20),
  add constraint finance_expense_request_approvals_step_type_check check (step_type in ('hierarchy','accounting')),
  add constraint finance_expense_request_approvals_request_cycle_stage_key unique (request_id,cycle,stage);

alter table public.finance_expense_requests
  drop constraint if exists finance_expense_requests_current_stage_check;
alter table public.finance_expense_requests
  add constraint finance_expense_requests_current_stage_check check (current_stage between 1 and 20),
  add constraint finance_expense_requests_workflow_cycle_check check (workflow_cycle >= 1),
  add constraint finance_expense_requests_workflow_step_count_check check (workflow_step_count between 1 and 20);

create index if not exists idx_finance_expense_requests_current_approver
  on public.finance_expense_requests(current_approver_user_id,status,current_stage);
create index if not exists idx_finance_expense_approvals_assigned_user
  on public.finance_expense_request_approvals(assigned_approver_user_id,cycle,status);
create index if not exists idx_finance_expense_approvals_request_cycle
  on public.finance_expense_request_approvals(request_id,cycle,stage);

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
  if not exists(select 1 from public.user_roles ur where ur.user_id=(select p.user_id from public.profiles p where p.id=p_requester_profile_id) and ur.role='pdg') then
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
$function$;

revoke all on function private.finance_expense_approval_route(uuid) from public,anon,authenticated;

create or replace function private.finance_user_can_read_expense_request(p_request_id uuid,p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_user_id is not null and exists(
    select 1 from public.finance_expense_requests r
    where r.id=p_request_id
      and (
        r.requester_user_id=p_user_id
        or r.current_approver_user_id=p_user_id
        or private.crm_is_global_admin(p_user_id)
        or private.crm_user_has_role_permission(p_user_id,'finance.expenses')
        or private.crm_user_has_role_permission(p_user_id,'finance.manage_accounting')
        or private.crm_user_has_role_permission(p_user_id,'finance.manage')
        or exists(
          select 1 from public.finance_expense_request_approvals a
          where a.request_id=r.id
            and (a.assigned_approver_user_id=p_user_id or a.approver_user_id=p_user_id)
        )
      )
  );
$function$;

revoke all on function private.finance_user_can_read_expense_request(uuid,uuid) from public,anon,authenticated;

drop policy if exists "finance expense requests read owner and approvers" on public.finance_expense_requests;
create policy "finance expense requests read by workflow and accounting scope"
on public.finance_expense_requests for select to authenticated
using (private.finance_user_can_read_expense_request(id,(select auth.uid())));

drop policy if exists "finance expense approvals read owner and approvers" on public.finance_expense_request_approvals;
create policy "finance expense approvals read by workflow and accounting scope"
on public.finance_expense_request_approvals for select to authenticated
using (private.finance_user_can_read_expense_request(request_id,(select auth.uid())));

create or replace function public.finance_can_manage()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select private.is_pdg((select auth.uid()))
    or private.crm_has_role_permission('finance.manage')
    or private.crm_has_role_permission('finance.expenses')
    or private.crm_has_role_permission('finance.manage_accounting')
    or private.crm_has_role_permission('finance.associates');
$function$;

create or replace function public.finance_submit_expense_request(
  p_category text,
  p_amount numeric,
  p_expense_date date,
  p_description text,
  p_beneficiary text default null,
  p_profile_id uuid default null,
  p_proof_paths jsonb default '[]'::jsonb,
  p_request_id uuid default null,
  p_payment_method text default 'mobile_money',
  p_reference text default null,
  p_gross_amount numeric default null,
  p_fee_amount numeric default 0,
  p_fee_applied boolean default false,
  p_is_direct_cost boolean default false,
  p_proof_names jsonb default '[]'::jsonb,
  p_proof_mime_types jsonb default '[]'::jsonb,
  p_client_id uuid default null,
  p_plantation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_requester_profile_id uuid;
  v_requester_role_code text;
  v_department text;
  v_team_id uuid;
  v_region_id uuid;
  v_district_id uuid;
  v_id uuid;
  v_cycle smallint;
  v_route jsonb;
  v_step jsonb;
  v_stage smallint := 0;
  v_gross numeric(14,2);
  v_fee numeric(14,2);
  v_reference text;
  v_saved jsonb;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p_category),'')='' or coalesce(p_amount,0)<=0 then
    raise exception 'Catégorie et montant positif obligatoires';
  end if;
  if p_expense_date is null then raise exception 'Date de sortie obligatoire'; end if;
  if coalesce(p_payment_method,'') not in ('especes','mobile_money','virement') then
    raise exception 'Mode de paiement invalide';
  end if;
  if jsonb_typeof(coalesce(p_proof_paths,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_names,'[]'::jsonb))<>'array'
     or jsonb_typeof(coalesce(p_proof_mime_types,'[]'::jsonb))<>'array' then
    raise exception 'Format des justificatifs invalide';
  end if;
  if jsonb_array_length(coalesce(p_proof_paths,'[]'::jsonb))>25 then
    raise exception 'Maximum 25 justificatifs par demande';
  end if;
  v_gross := coalesce(p_gross_amount,p_amount);
  v_fee := coalesce(p_fee_amount,0);
  if v_gross<=0 or v_fee<0 or p_amount<>v_gross+v_fee then
    raise exception 'Le montant total doit correspondre au montant et aux frais';
  end if;
  if coalesce(p_fee_applied,false) and p_payment_method='especes' then
    raise exception 'Les frais ne s’appliquent pas aux paiements en espèces';
  end if;
  if not coalesce(p_fee_applied,false) and v_fee<>0 then
    raise exception 'Des frais ne peuvent être enregistrés sans activation de l’option';
  end if;

  select p.id,p.departement,p.equipe_id,p.region_id,p.district_id,ur.role
    into v_requester_profile_id,v_department,v_team_id,v_region_id,v_district_id,v_requester_role_code
  from public.profiles p
  left join lateral (
    select ur0.role from public.user_roles ur0
    where ur0.user_id=p.user_id
    order by ur0.is_primary desc,ur0.created_at desc limit 1
  ) ur on true
  where p.user_id=v_uid and p.actif is true
  limit 1;
  if v_requester_profile_id is null then raise exception 'Un profil interne actif est requis pour transmettre une dépense.'; end if;

  v_route := private.finance_expense_approval_route(v_requester_profile_id);
  if jsonb_typeof(v_route)<>'array' or jsonb_array_length(v_route)<1 or jsonb_array_length(v_route)>20 then
    raise exception 'Le circuit de validation n’a pas pu être construit.';
  end if;

  if p_request_id is null then
    v_cycle := 1;
    insert into public.finance_expense_requests(
      requester_user_id,requester_profile_id,category,amount,gross_amount,fee_amount,fee_applied,
      expense_date,description,beneficiary,beneficiary_profile_id,proof_paths,proof_names,proof_mime_types,
      payment_method,reference,is_direct_cost,client_id,plantation_id,status,current_stage,decided_at,
      department,requester_role_code,requester_team_id,requester_region_id,requester_district_id,
      workflow_cycle,workflow_step_count,workflow_snapshot,submitted_at,updated_at
    ) values (
      v_uid,v_requester_profile_id,trim(p_category),p_amount,v_gross,v_fee,coalesce(p_fee_applied,false),
      p_expense_date,nullif(trim(coalesce(p_description,'')),''),nullif(trim(p_beneficiary),''),p_profile_id,
      coalesce(p_proof_paths,'[]'::jsonb),coalesce(p_proof_names,'[]'::jsonb),coalesce(p_proof_mime_types,'[]'::jsonb),
      p_payment_method,nullif(trim(p_reference),''),coalesce(p_is_direct_cost,false),p_client_id,p_plantation_id,
      'pending',1,null,v_department,v_requester_role_code,v_team_id,v_region_id,v_district_id,
      v_cycle,jsonb_array_length(v_route),v_route,now(),now()
    ) returning id into v_id;
  else
    select id,workflow_cycle+1 into v_id,v_cycle
    from public.finance_expense_requests
    where id=p_request_id and requester_user_id=v_uid and status='rejected'
    for update;
    if v_id is null then
      raise exception 'Modification autorisée uniquement après rejet, pour votre propre demande';
    end if;
    update public.finance_expense_requests set
      category=trim(p_category),amount=p_amount,gross_amount=v_gross,fee_amount=v_fee,
      fee_applied=coalesce(p_fee_applied,false),expense_date=p_expense_date,
      description=nullif(trim(coalesce(p_description,'')),''),
      beneficiary=nullif(trim(p_beneficiary),''),beneficiary_profile_id=p_profile_id,
      proof_paths=coalesce(p_proof_paths,'[]'::jsonb),proof_names=coalesce(p_proof_names,'[]'::jsonb),
      proof_mime_types=coalesce(p_proof_mime_types,'[]'::jsonb),payment_method=p_payment_method,
      reference=nullif(trim(p_reference),''),is_direct_cost=coalesce(p_is_direct_cost,false),
      client_id=p_client_id,plantation_id=p_plantation_id,status='pending',current_stage=1,
      rejection_comment=null,submitted_at=now(),updated_at=now(),decided_at=null,
      department=v_department,requester_role_code=v_requester_role_code,
      requester_team_id=v_team_id,requester_region_id=v_region_id,requester_district_id=v_district_id,
      workflow_cycle=v_cycle,workflow_step_count=jsonb_array_length(v_route),workflow_snapshot=v_route,
      current_approver_profile_id=null,current_approver_user_id=null
    where id=v_id;
  end if;

  for v_step in select value from jsonb_array_elements(v_route)
  loop
    v_stage := (v_step->>'stage')::smallint;
    insert into public.finance_expense_request_approvals(
      request_id,stage,role_code,status,approver_user_id,comment,decided_at,
      cycle,step_type,step_label,assigned_approver_profile_id,assigned_approver_user_id,
      department,scope_snapshot
    ) values (
      v_id,v_stage,v_step->>'role_code','pending',null,null,null,
      v_cycle,v_step->>'step_type',v_step->>'step_label',
      nullif(v_step->>'assigned_approver_profile_id','')::uuid,
      nullif(v_step->>'assigned_approver_user_id','')::uuid,
      v_step->>'department',coalesce(v_step->'scope_snapshot','{}'::jsonb)
    );
  end loop;

  update public.finance_expense_requests set
    current_approver_profile_id=nullif(v_route->0->>'assigned_approver_profile_id','')::uuid,
    current_approver_user_id=nullif(v_route->0->>'assigned_approver_user_id','')::uuid
  where id=v_id;

  return v_id;
end;
$function$;

create or replace function public.finance_review_expense_request(
  p_request_id uuid,
  p_decision text,
  p_comment text default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  v_uid uuid := auth.uid();
  v_req public.finance_expense_requests%rowtype;
  v_step public.finance_expense_request_approvals%rowtype;
  v_next public.finance_expense_request_approvals%rowtype;
  v_is_pdg boolean := false;
  v_is_dg boolean := false;
  v_can_accounting boolean := false;
  v_saved jsonb;
  v_reference text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if p_decision not in ('approve','reject') then raise exception 'Décision invalide'; end if;
  if p_decision='reject' and coalesce(trim(p_comment),'')='' then raise exception 'Un motif est obligatoire pour rejeter'; end if;

  select * into v_req from public.finance_expense_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'Demande introuvable ou déjà traitée'; end if;

  select exists(select 1 from public.user_roles where user_id=v_uid and role='pdg'),
         exists(select 1 from public.user_roles where user_id=v_uid and role='dg')
    into v_is_pdg,v_is_dg;

  if v_is_dg and not v_is_pdg then
    raise exception 'Le DG dispose d’un accès de consultation et de suivi, sans validation des dépenses.';
  end if;

  select * into v_step
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage=v_req.current_stage
  for update;
  if not found then raise exception 'Étape de validation introuvable.'; end if;

  if v_is_pdg then
    if p_decision='reject' then
      update public.finance_expense_request_approvals
      set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
      where id=v_step.id;
      update public.finance_expense_requests
      set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
          current_approver_profile_id=null,current_approver_user_id=null
      where id=p_request_id;
      return jsonb_build_object('status','rejected','stage',v_step.stage,'actor','pdg');
    end if;

    update public.finance_expense_request_approvals
    set status=case when stage=v_req.workflow_step_count then 'approved' else 'auto_approved' end,
        approver_user_id=v_uid,
        comment=case when stage=v_req.workflow_step_count then nullif(trim(p_comment),'')
          else 'Étape clôturée par le PDG dans le cadre de son pouvoir global.' end,
        decided_at=now()
    where request_id=p_request_id and cycle=v_req.workflow_cycle and status='pending';

    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=workflow_step_count,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,'actor','pdg',
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  if v_step.step_type='accounting' then
    v_can_accounting :=
      private.crm_has_role_permission('finance.expenses')
      or private.crm_has_role_permission('finance.manage_accounting')
      or private.crm_has_role_permission('finance.manage');
    if not v_can_accounting then
      raise exception 'Cette étape est réservée aux utilisateurs disposant des permissions comptables.';
    end if;
  else
    if v_step.assigned_approver_user_id is distinct from v_uid
       or not private.crm_has_role_permission('finance.approve_expenses') then
      raise exception 'Cette dépense ne relève pas de votre responsabilité ou de votre périmètre.';
    end if;
  end if;

  if p_decision='reject' then
    update public.finance_expense_request_approvals
    set status='rejected',approver_user_id=v_uid,comment=trim(p_comment),decided_at=now()
    where id=v_step.id;
    update public.finance_expense_requests
    set status='rejected',rejection_comment=trim(p_comment),updated_at=now(),decided_at=now(),
        current_approver_profile_id=null,current_approver_user_id=null
    where id=p_request_id;
    return jsonb_build_object('status','rejected','stage',v_step.stage);
  end if;

  update public.finance_expense_request_approvals
  set status='approved',approver_user_id=v_uid,comment=nullif(trim(p_comment),''),decided_at=now()
  where id=v_step.id;

  if v_step.step_type='accounting' then
    v_reference:=coalesce(nullif(trim(v_req.reference),''),'FDR-'||upper(substr(replace(v_req.id::text,'-',''),1,12)));
    v_saved:=public.finance_save_paid_expense(
      null,v_req.category,v_req.amount,coalesce(v_req.gross_amount,v_req.amount),
      coalesce(v_req.fee_amount,0),coalesce(v_req.fee_applied,false),v_req.expense_date,
      coalesce(v_req.payment_method,'mobile_money'),v_reference,v_req.beneficiary_profile_id,
      v_req.beneficiary,v_req.client_id,v_req.plantation_id,coalesce(v_req.is_direct_cost,false),
      v_req.description,
      case when jsonb_array_length(coalesce(v_req.proof_paths,'[]'::jsonb))>0 then v_req.proof_paths::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_names,'[]'::jsonb))>0 then v_req.proof_names::text else null end,
      case when jsonb_array_length(coalesce(v_req.proof_mime_types,'[]'::jsonb))>0 then v_req.proof_mime_types::text else null end
    );
    update public.finance_transactions set source_type='finance_expense_request',source_id=v_req.id
    where id=(v_saved->>'transaction_id')::uuid;
    update public.finance_expense_requests set
      status='approved',current_stage=v_step.stage,updated_at=now(),decided_at=now(),
      current_approver_profile_id=null,current_approver_user_id=null,
      accounting_expense_id=(v_saved->>'expense_id')::uuid,
      accounting_transaction_id=(v_saved->>'transaction_id')::uuid
    where id=p_request_id;
    return jsonb_build_object('status','approved','stage',v_step.stage,
      'accounting_expense_id',v_saved->>'expense_id',
      'accounting_transaction_id',v_saved->>'transaction_id');
  end if;

  select * into v_next
  from public.finance_expense_request_approvals
  where request_id=p_request_id and cycle=v_req.workflow_cycle and stage>v_step.stage
  order by stage
  limit 1;
  if not found then raise exception 'Aucune étape suivante n’est configurée pour cette dépense.'; end if;

  update public.finance_expense_requests set
    current_stage=v_next.stage,
    current_approver_profile_id=v_next.assigned_approver_profile_id,
    current_approver_user_id=v_next.assigned_approver_user_id,
    updated_at=now()
  where id=p_request_id;

  return jsonb_build_object('status','pending','stage',v_step.stage,'next_stage',v_next.stage,
    'next_label',v_next.step_label,'next_approver_user_id',v_next.assigned_approver_user_id);
end;
$function$;

grant execute on function public.finance_submit_expense_request(text,numeric,date,text,text,uuid,jsonb,uuid,text,text,numeric,numeric,boolean,boolean,jsonb,jsonb,uuid,uuid) to authenticated;
grant execute on function public.finance_review_expense_request(uuid,text,text) to authenticated;

commit;
