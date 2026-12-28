alter table public.activity_journal add column if not exists est_technique boolean not null default false;

create or replace function private.journal_describe(p_entite text, p_action text, p_cible text, p_operation text)
returns table(summary text, module_label text, technique boolean)
language plpgsql immutable set search_path = ''
as $$
declare
  v_ent text := lower(coalesce(p_entite,''));
  v_act text := coalesce(p_action,'');
  v_op text := lower(coalesce(p_operation,''));
  v_obj text; v_mod text; v_tech boolean := false;
  v_cible text := nullif(trim(coalesce(p_cible,'')),'');
begin
  if v_cible ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_cible := null; end if;
  select o.obj, o.mod, o.tech into v_obj, v_mod, v_tech from (values
    ('clients','du client','Clients',false),
    ('acquisitions','de l''acquisition','Clients',false),
    ('leads','du contact','Prospection',false),
    ('prospects','du prospect','Prospection',false),
    ('proprietaires_terres','du propriétaire foncier','Foncier',false),
    ('conventions_foncieres','de la convention foncière','Foncier',false),
    ('parcelles','de la parcelle','Foncier',false),
    ('plantations','de la plantation','Plantations & suivi technique',false),
    ('paiements','du paiement client','Finances',false),
    ('commissions','de la commission','Finances',false),
    ('finance_transactions','de l''opération financière','Finances',false),
    ('finance_expenses','de la dépense','Finances',false),
    ('finance_expense_payments','du règlement de dépense','Finances',false),
    ('finance_payouts','du versement','Finances',false),
    ('finance_payout_batches','du lot de versements','Finances',false),
    ('finance_payout_beneficiaries','du bénéficiaire de versement','Finances',false),
    ('finance_associate_transactions','de l''opération d''associé','Finances',false),
    ('portefeuilles','du portefeuille','Finances',false),
    ('portefeuille_versements','du versement de portefeuille','Finances',false),
    ('portefeuille_versement_lignes','d''une ligne de versement','Finances',true),
    ('portefeuille_versement_paiements','d''un rattachement de versement','Finances',true),
    ('offres','de l''offre','Administration',false),
    ('promotions','de la promotion','Administration',false),
    ('profiles','du collaborateur','Administration',false),
    ('user_roles','du rôle d''un collaborateur','Administration',false),
    ('app_roles','du rôle','Administration',false),
    ('role_permissions','des autorisations d''un rôle','Administration',false),
    ('user_permission_overrides','des autorisations d''un collaborateur','Administration',false),
    ('zone_assignments','de la zone d''un collaborateur','Administration',false),
    ('account_requests','de la demande de compte','Administration',false),
    ('account_request_photo','d''un document de demande de compte','Administration',false),
    ('notification_templates','du modèle de notification','Administration',false),
    ('cartes_personnel','de la carte du personnel','Administration',false),
    ('crm_parties','de la fiche d''identité','Identités CRM',false),
    ('workspace_events','de l''événement','AgriCapital 360',false),
    ('workspace_reminders','du rappel','AgriCapital 360',false),
    ('workspace_tasks','de la tâche','AgriCapital 360',false),
    ('workspace_documents','du document','AgriCapital 360',false),
    ('internal_meetings','de la réunion','AgriCapital 360',false),
    ('portail_messages','du message client','Messagerie',false),
    ('internal_messages','d''un message interne','Messagerie',true),
    ('internal_conversations','d''une conversation','Messagerie',true),
    ('internal_meeting_participants','d''un participant de réunion','AgriCapital 360',true),
    ('workspace_event_participants','d''un participant d''événement','AgriCapital 360',true),
    ('workspace_document_members','d''un accès document','AgriCapital 360',true),
    ('workspace_document_versions','d''une version de document','AgriCapital 360',true),
    ('crm_party_links','d''un lien d''identité','Identités CRM',true)
  ) as o(ent,obj,mod,tech) where o.ent = v_ent;
  if v_ent = 'account_request_photo' then
    summary := case
      when v_op like 'piece_identite%' then 'Pièce d''identité déposée pour une demande de compte'
      when v_op like 'contrat%' then 'Contrat signé déposé pour une demande de compte'
      else 'Photo déposée pour une demande de compte' end;
    module_label := 'Administration'; technique := false; return next; return;
  end if;
  if v_obj is null then
    summary := v_act || coalesce(' : ' || left(v_cible,80), '');
    module_label := 'Administration'; technique := false; return next; return;
  end if;
  summary := v_act || ' ' || v_obj || coalesce(' ' || left(v_cible,80), '');
  module_label := v_mod; technique := v_tech; return next;
end $$;

create or replace function public.activity_journal_humanize()
returns trigger language plpgsql set search_path = '' as $$
declare r record;
begin
  select * into r from private.journal_describe(new.detail->>'table_name', new.action_label, new.detail->>'cible', new.detail->>'operation');
  new.summary := r.summary; new.module_label := r.module_label; new.est_technique := r.technique;
  if new.detail->>'source' = 'trigger' and new.detail->>'table_name' is null and new.occurred_at < '2026-12-10'::timestamptz then
    new.est_technique := true;
  end if;
  return new;
end $$;
drop trigger if exists trg_activity_journal_humanize on public.activity_journal;
create trigger trg_activity_journal_humanize before insert on public.activity_journal
for each row execute function public.activity_journal_humanize();
revoke all on function public.activity_journal_humanize() from public, anon, authenticated;
revoke all on function private.journal_describe(text,text,text,text) from public, anon, authenticated;

update public.activity_journal j set est_technique = true
where j.detail->>'source' = 'trigger' and j.detail->>'table_name' is null and j.occurred_at < '2026-12-10'::timestamptz;

update public.activity_journal j set
  summary = (select d.summary from private.journal_describe(j.detail->>'table_name', j.action_label, j.detail->>'cible', j.detail->>'operation') d),
  module_label = (select d.module_label from private.journal_describe(j.detail->>'table_name', j.action_label, j.detail->>'cible', j.detail->>'operation') d),
  est_technique = j.est_technique or (select d.technique from private.journal_describe(j.detail->>'table_name', j.action_label, j.detail->>'cible', j.detail->>'operation') d)
where j.detail->>'table_name' is not null;

create or replace function public.activity_journal_history(p_limit integer, p_offset integer, p_search text, p_actor text, p_module text, p_from date, p_to date)
 returns table(id uuid, occurred_at timestamptz, actor_id uuid, actor_label text, module_label text, action_label text, summary text, detail jsonb, total_count bigint)
 language plpgsql stable set search_path to ''
as $fn$
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.view_audit') then
    raise exception 'Accès refusé à la traçabilité.' using errcode='42501';
  end if;
  return query
  with filtered as materialized (
    select j.id, j.occurred_at, j.actor_id, j.actor_label, j.module_label, j.action_label, j.summary, j.detail
    from public.activity_journal j
    where j.actor_id is not null and not j.est_technique
      and (nullif(trim(p_search),'') is null or
        position(lower(trim(p_search)) in lower(concat_ws(' ', j.actor_label, j.module_label, j.action_label, j.summary, j.detail->>'cible'))) > 0)
      and (nullif(trim(p_actor),'') is null or j.actor_label ilike '%' || trim(p_actor) || '%')
      and (nullif(trim(p_module),'') is null or j.module_label = p_module)
      and (p_from is null or j.occurred_at >= p_from::timestamptz)
      and (p_to is null or j.occurred_at < (p_to + 1)::timestamptz)
  )
  select f.id, f.occurred_at, f.actor_id, f.actor_label, f.module_label, f.action_label, f.summary, f.detail,
         (select count(*) from filtered)
  from filtered f
  order by f.occurred_at desc, f.id desc
  limit greatest(1,least(coalesce(p_limit,50),100))
  offset greatest(0,coalesce(p_offset,0));
end;
$fn$;

create or replace function public.activity_journal_recent(p_limit integer default 5)
 returns table(id uuid, occurred_at timestamptz, actor_label text, module_label text, action_label text, summary text, detail jsonb)
 language sql stable security definer set search_path to ''
as $fn$
  select j.id, j.occurred_at, j.actor_label, j.module_label, j.action_label, j.summary,
         jsonb_strip_nulls(jsonb_build_object('cible', j.detail->>'cible'))
  from public.activity_journal j
  where j.actor_id is not null and not j.est_technique and auth.uid() is not null
    and exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.type_compte = 'interne' and coalesce(p.actif,true))
  order by j.occurred_at desc
  limit greatest(1,least(coalesce(p_limit,5),5));
$fn$;
