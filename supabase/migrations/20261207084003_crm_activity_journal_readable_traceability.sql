-- Journal d'activité lisible du CRM : résumé accessible à l'équipe, détails réservés aux personnes habilitées.
create table if not exists public.activity_journal (
  id uuid primary key default gen_random_uuid(),
  occurred_at timestamptz not null default now(),
  actor_id uuid,
  actor_label text not null default 'Utilisateur',
  module_label text not null default 'Espace de travail',
  action_label text not null,
  summary text not null,
  detail jsonb not null default '{}'::jsonb
);
create index if not exists activity_journal_occurred_at_idx on public.activity_journal (occurred_at desc);
alter table public.activity_journal enable row level security;
revoke all on public.activity_journal from anon, authenticated;
grant select, insert on public.activity_journal to service_role;

create or replace function public.activity_journal_capture_audit()
returns trigger language plpgsql security definer set search_path = public
as $$
declare v_module text; v_action text; v_actor text; v_target text; v_summary text;
begin
  v_module := case
    when lower(coalesce(new.entite,'')) like '%client%' or lower(coalesce(new.entite,'')) like '%beneficiaire%' then 'Clients'
    when lower(coalesce(new.entite,'')) like '%lead%' or lower(coalesce(new.entite,'')) like '%prospect%' then 'Prospection'
    when lower(coalesce(new.entite,'')) like '%expense%' or lower(coalesce(new.entite,'')) like '%finance%' then 'Finances'
    when lower(coalesce(new.entite,'')) like '%profile%' or lower(coalesce(new.entite,'')) like '%user%' or lower(coalesce(new.entite,'')) like '%role%' then 'Administration'
    when lower(coalesce(new.entite,'')) like '%message%' or lower(coalesce(new.entite,'')) like '%mail%' then 'Messagerie'
    else 'Espace de travail' end;
  v_action := case
    when lower(coalesce(new.action,'')) in ('insert','create') or lower(coalesce(new.action,'')) like '%creation%' then 'Création'
    when lower(coalesce(new.action,'')) in ('update','edit') or lower(coalesce(new.action,'')) like '%modification%' then 'Modification'
    when lower(coalesce(new.action,'')) in ('delete','remove') or lower(coalesce(new.action,'')) like '%suppression%' then 'Suppression'
    when lower(coalesce(new.action,'')) like '%validation%' or lower(coalesce(new.action,'')) like '%approbation%' then 'Validation'
    else regexp_replace(replace(coalesce(new.action,'Action réalisée'),'_',' '), '\s+', ' ', 'g') end;
  v_actor := coalesce(nullif(new.acteur_libelle,''),'Utilisateur');
  v_target := nullif(new.cible_libelle,'');
  v_summary := v_action || case when v_target is not null then ' : ' || left(v_target,100) else '' end;
  insert into public.activity_journal(actor_id,actor_label,module_label,action_label,summary,detail,occurred_at)
  values (new.acteur_user_id,v_actor,v_module,left(v_action,100),left(v_summary,220),
    jsonb_strip_nulls(jsonb_build_object('description',nullif(new.details,''),'cible',v_target,'statut',nullif(new.statut,''),'source',nullif(new.source,''))),
    coalesce(new.created_at,now()));
  return new;
end;
$$;
drop trigger if exists trg_activity_journal_capture_audit on public.admin_audit_logs;
create trigger trg_activity_journal_capture_audit after insert on public.admin_audit_logs
for each row execute function public.activity_journal_capture_audit();

create or replace function public.activity_journal_recent(p_limit integer default 5)
returns table(id uuid,occurred_at timestamptz,actor_label text,module_label text,action_label text,summary text)
language sql stable security definer set search_path=public
as $$
 select j.id,j.occurred_at,j.actor_label,j.module_label,j.action_label,j.summary
 from public.activity_journal j
 where auth.uid() is not null and exists(select 1 from public.profiles p where p.user_id=auth.uid() and p.type_compte='interne' and coalesce(p.actif,true))
 order by j.occurred_at desc limit greatest(1,least(coalesce(p_limit,5),5));
$$;
create or replace function public.activity_journal_history(p_limit integer default 100,p_offset integer default 0)
returns table(id uuid,occurred_at timestamptz,actor_label text,module_label text,action_label text,summary text,detail jsonb)
language plpgsql stable security definer set search_path=public
as $$
begin
 if auth.uid() is null or not private.crm_user_has_role_permission(auth.uid(),'parametres.view_audit') then
  raise exception 'Accès refusé à la traçabilité.' using errcode='42501';
 end if;
 return query select j.id,j.occurred_at,j.actor_label,j.module_label,j.action_label,j.summary,j.detail
 from public.activity_journal j order by j.occurred_at desc
 limit greatest(1,least(coalesce(p_limit,100),500)) offset greatest(0,coalesce(p_offset,0));
end;
$$;
revoke all on function public.activity_journal_recent(integer) from public,anon;
revoke all on function public.activity_journal_history(integer,integer) from public,anon;
grant execute on function public.activity_journal_recent(integer) to authenticated;
grant execute on function public.activity_journal_history(integer,integer) to authenticated;
