-- ARCHIVE HISTORIQUE VITRINE — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261003023230 | fix_visitor_tracking_and_baseline

ALTER TABLE public.page_visits
  ADD COLUMN IF NOT EXISTS country_code text,
  ADD COLUMN IF NOT EXISTS region text;

DROP TRIGGER IF EXISTS page_visits_bump_visitor_counters ON public.page_visits;
CREATE TRIGGER page_visits_bump_visitor_counters
AFTER INSERT ON public.page_visits
FOR EACH ROW EXECUTE FUNCTION public.bump_visitor_counters();

UPDATE public.visitor_counters
SET total_visitors = GREATEST(total_visitors, 7698),
    weekly_visitors = 0,
    week_started_at = date_trunc('week', now()),
    updated_at = now()
WHERE id = 'public';

INSERT INTO public.visitor_counters (id,total_visitors,weekly_visitors,week_started_at,updated_at)
VALUES ('public',7698,0,date_trunc('week',now()),now())
ON CONFLICT (id) DO NOTHING;


-- MIGRATION 20261003023451 | dedupe_page_visit_counter_trigger
DROP TRIGGER IF EXISTS trg_bump_visitor_counters ON public.page_visits;

-- MIGRATION 20261003223857 | create_managed_digital_shop_v2
create table if not exists public.service_categories (id uuid primary key default gen_random_uuid(), slug text not null unique, title text not null, subtitle text, icon text, is_published boolean not null default true, sort_order integer not null default 0, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.services (id uuid primary key default gen_random_uuid(), category_id uuid references public.service_categories(id) on delete set null, slug text not null unique, title text not null, description text, price numeric(14,2), price_note text, bullets jsonb not null default '[]'::jsonb, image_url text, delivery_note text, is_orderable boolean not null default true, is_published boolean not null default true, is_featured boolean not null default false, sort_order integer not null default 0, metadata jsonb not null default '{}'::jsonb, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.service_orders (id uuid primary key default gen_random_uuid(), order_number text not null unique default ('CMD-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))), service_id uuid references public.services(id) on delete set null, service_slug text, service_title text not null, amount numeric(14,2) not null default 0, currency text not null default 'XOF', customer_name text not null, customer_email text not null, customer_phone text, customer_company text, message text, options jsonb not null default '{}'::jsonb, status text not null default 'nouvelle' check (status in ('nouvelle','en_discussion','validee','en_production','livree','annulee')), payment_status text not null default 'en_attente' check (payment_status in ('en_attente','acompte','paye','rembourse')), payment_provider text, payment_reference text, internal_notes text, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.service_order_events (id uuid primary key default gen_random_uuid(), order_id uuid not null references public.service_orders(id) on delete cascade, status text not null, note text, created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now());
create index if not exists services_category_idx on public.services(category_id);
create index if not exists services_public_idx on public.services(is_published, is_orderable, sort_order);
create index if not exists service_orders_status_idx on public.service_orders(status, created_at desc);
create index if not exists service_orders_email_idx on public.service_orders(customer_email);
create index if not exists service_order_events_order_idx on public.service_order_events(order_id, created_at desc);
alter table public.service_categories enable row level security;
alter table public.services enable row level security;
alter table public.service_orders enable row level security;
alter table public.service_order_events enable row level security;
drop policy if exists "Public can view published service categories" on public.service_categories;
create policy "Public can view published service categories" on public.service_categories for select to anon, authenticated using (is_published = true);
drop policy if exists "Admins manage service categories" on public.service_categories;
create policy "Admins manage service categories" on public.service_categories for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "Public can view published services" on public.services;
create policy "Public can view published services" on public.services for select to anon, authenticated using (is_published = true and is_orderable = true);
drop policy if exists "Admins manage services" on public.services;
create policy "Admins manage services" on public.services for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "Anyone can create service orders" on public.service_orders;
create policy "Anyone can create service orders" on public.service_orders for insert to anon, authenticated with check (customer_name <> '' and customer_email <> '' and service_title <> '');
drop policy if exists "Admins manage service orders" on public.service_orders;
create policy "Admins manage service orders" on public.service_orders for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "Admins manage service order events" on public.service_order_events;
create policy "Admins manage service order events" on public.service_order_events for all to authenticated using (public.is_admin()) with check (public.is_admin());
create or replace function public.touch_service_catalog_updated_at() returns trigger language plpgsql as $fn$ begin new.updated_at = now(); return new; end; $fn$;
drop trigger if exists service_categories_updated_at on public.service_categories;
create trigger service_categories_updated_at before update on public.service_categories for each row execute function public.touch_service_catalog_updated_at();
drop trigger if exists services_updated_at on public.services;
create trigger services_updated_at before update on public.services for each row execute function public.touch_service_catalog_updated_at();
drop trigger if exists service_orders_updated_at on public.service_orders;
create trigger service_orders_updated_at before update on public.service_orders for each row execute function public.touch_service_catalog_updated_at();
insert into public.service_categories (slug,title,subtitle,icon,sort_order) values
('web','Web & solutions digitales','Sites, applications, plateformes, CRM, outils métier et intégrations API.','web',10),
('video','Vidéo & création IA','Publicités, vidéos avec voix off, synchronisation labiale et contenus IA.','video',20),
('audio','Audio & musique','Jingles, voix off, créations audio et chansons personnalisées assistées par IA.','audio',30),
('ia','Intelligence artificielle','Intégration IA sur mesure, adaptée à votre activité et à vos outils existants.','ia',40)
on conflict (slug) do update set title=excluded.title, subtitle=excluded.subtitle, icon=excluded.icon, sort_order=excluded.sort_order;
insert into public.services (category_id,slug,title,description,price,price_note,bullets,sort_order) values
((select id from public.service_categories where slug='web'),'site-essentiel','Site vitrine essentiel','Présence professionnelle rapide à mettre en ligne, responsive et optimisée SEO.',100000,null,'["Jusqu''à 5 sections","Formulaire de contact","Optimisation mobile & SEO de base"]'::jsonb,10),
((select id from public.service_categories where slug='web'),'site-moderne','Site vitrine moderne & évolutif','Design premium, animations maîtrisées, contenu administrable et évolutif.',550000,null,'["Design sur mesure","Espace d’administration","SEO avancé & performances"]'::jsonb,20),
((select id from public.service_categories where slug='web'),'app-web','Applications web & plateformes','Applications métier, espaces membres, tableaux de bord et back-offices.',350000,null,'["Authentification","Base de données","Tableaux de bord"]'::jsonb,30),
((select id from public.service_categories where slug='web'),'crm','CRM / outils métier','Pipeline commercial, gestion des dossiers, automatisations internes.',null,'Sur devis','[]'::jsonb,40),
((select id from public.service_categories where slug='web'),'leads','Plateformes commerciales / génération de leads','Tunnel d’acquisition, formulaires qualifiés, suivi et relances.',250000,null,'[]'::jsonb,50),
((select id from public.service_categories where slug='web'),'ecommerce','E-commerce avancé','Catalogue, panier, paiement Mobile Money et carte bancaire, logistique.',null,'Sur mesure','[]'::jsonb,60),
((select id from public.service_categories where slug='video'),'video-voixoff','Vidéo avec voix off','Maximum 60 secondes.',15000,null,'[]'::jsonb,10),
((select id from public.service_categories where slug='video'),'video-lipsync-2','Synchronisation labiale — 2 personnages principaux',null,20000,null,'[]'::jsonb,20),
((select id from public.service_categories where slug='video'),'video-lipsync-4','Synchronisation labiale — 4 personnages principaux',null,25000,null,'[]'::jsonb,30),
((select id from public.service_categories where slug='video'),'video-lipsync-multi','Synchronisation labiale — plusieurs personnages',null,null,'Sur devis','[]'::jsonb,40),
((select id from public.service_categories where slug='video'),'video-personnalisee','Vidéo personnalisée','Scénario, univers visuel et format définis avec vous.',null,'Sur devis','[]'::jsonb,50),
((select id from public.service_categories where slug='audio'),'jingle','Jingle audio personnalisé','Pour marques, produits, entreprises, événements, campagnes, émissions, etc.',15000,'À partir de','[]'::jsonb,10),
((select id from public.service_categories where slug='audio'),'chanson','Chanson personnalisée assistée par IA','Durée minimale : 2 min 30.',15000,'À partir de','[]'::jsonb,20),
((select id from public.service_categories where slug='audio'),'mini-clip','Mini-clip musical personnalisé','Durée minimale : 2 min 30.',45000,'À partir de','["Photos fournies","Univers visuel personnalisé","Musique & paroles","Scénario","Animation IA"]'::jsonb,30),
((select id from public.service_categories where slug='ia'),'ia-assistant','Assistant virtuel & chatbot',null,null,'Sur mesure','[]'::jsonb,10),
((select id from public.service_categories where slug='ia'),'ia-contenu','Génération de contenu & automatisation',null,null,'Sur mesure','[]'::jsonb,20),
((select id from public.service_categories where slug='ia'),'ia-analyse','Analyse & traitement documentaire',null,null,'Sur mesure','[]'::jsonb,30),
((select id from public.service_categories where slug='ia'),'ia-integration','Intégration d’IA dans une application existante',null,null,'Sur mesure','[]'::jsonb,40)
on conflict (slug) do update set category_id=excluded.category_id,title=excluded.title,description=excluded.description,price=excluded.price,price_note=excluded.price_note,bullets=excluded.bullets,sort_order=excluded.sort_order;
create or replace function public.log_service_order_status() returns trigger language plpgsql as $fn$ begin if tg_op = 'INSERT' then insert into public.service_order_events(order_id,status,note,created_by) values (new.id,new.status,'Commande créée',auth.uid()); elsif new.status is distinct from old.status then insert into public.service_order_events(order_id,status,note,created_by) values (new.id,new.status,'Statut mis à jour',auth.uid()); end if; return new; end; $fn$;
drop trigger if exists service_order_status_event on public.service_orders;
create trigger service_order_status_event after insert or update of status on public.service_orders for each row execute function public.log_service_order_status();

-- MIGRATION 20261003224040 | harden_shop_catalog_functions
create or replace function public.touch_service_catalog_updated_at()
returns trigger language plpgsql
set search_path = public
as $fn$
begin
  new.updated_at = now();
  return new;
end;
$fn$;

create or replace function public.log_service_order_status()
returns trigger language plpgsql
set search_path = public
as $fn$
begin
  if tg_op = 'INSERT' then
    insert into public.service_order_events(order_id,status,note,created_by)
    values (new.id,new.status,'Commande créée',auth.uid());
  elsif new.status is distinct from old.status then
    insert into public.service_order_events(order_id,status,note,created_by)
    values (new.id,new.status,'Statut mis à jour',auth.uid());
  end if;
  return new;
end;
$fn$;

-- MIGRATION 20261003225047 | d8b08cb7-2bab-4738-8a67-c6a5f81f468c

DROP POLICY IF EXISTS "Anyone can submit news" ON public.news_submissions;
CREATE POLICY "Anyone can submit news" ON public.news_submissions FOR INSERT TO anon, authenticated
WITH CHECK (length(btrim(author_name)) BETWEEN 1 AND 200 AND author_email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND length(author_email) <= 255
  AND length(btrim(title)) BETWEEN 1 AND 300 AND length(btrim(content)) BETWEEN 1 AND 20000
  AND status = 'pending' AND reviewed_by IS NULL AND reviewed_at IS NULL AND published_news_id IS NULL AND review_notes IS NULL);

DROP POLICY IF EXISTS "Anyone can leave contact via chatbot" ON public.visitor_contacts;
CREATE POLICY "Anyone can leave contact via chatbot" ON public.visitor_contacts FOR INSERT TO anon, authenticated
WITH CHECK (length(btrim(session_id)) BETWEEN 1 AND 200
  AND (email IS NULL OR (length(email) <= 255 AND email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'))
  AND (phone IS NULL OR length(phone) <= 40)
  AND (first_name IS NULL OR length(first_name) <= 120) AND (last_name IS NULL OR length(last_name) <= 120));

DROP POLICY IF EXISTS "Anyone can submit a partnership request" ON public.partnership_requests;
CREATE POLICY "Anyone can submit a partnership request" ON public.partnership_requests FOR INSERT TO anon, authenticated
WITH CHECK (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND length(email) <= 255
  AND length(btrim(request_type)) BETWEEN 1 AND 100 AND length(btrim(partner_type)) BETWEEN 1 AND 100
  AND (message IS NULL OR length(message) <= 10000) AND status = 'pending' AND notes IS NULL);

DROP POLICY IF EXISTS "Anyone can subscribe" ON public.newsletter_subscribers;
CREATE POLICY "Anyone can subscribe" ON public.newsletter_subscribers FOR INSERT TO anon, authenticated
WITH CHECK (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND length(email) <= 255 AND is_active = true AND unsubscribed_at IS NULL);

DROP POLICY IF EXISTS "Anyone can record a page visit" ON public.page_visits;
CREATE POLICY "Anyone can record a page visit" ON public.page_visits FOR INSERT TO anon, authenticated
WITH CHECK (length(page_path) BETWEEN 1 AND 2048 AND length(visitor_id) BETWEEN 1 AND 200
  AND (user_agent IS NULL OR length(user_agent) <= 1024) AND (referrer IS NULL OR length(referrer) <= 2048));

DROP POLICY IF EXISTS "Anyone can submit a testimonial" ON public.testimonials;
CREATE POLICY "Anyone can submit a testimonial" ON public.testimonials FOR INSERT TO anon, authenticated
WITH CHECK (approved = false AND length(btrim(first_name)) BETWEEN 1 AND 120 AND length(btrim(last_name)) BETWEEN 1 AND 120
  AND length(btrim(testimonial)) BETWEEN 1 AND 5000 AND (email IS NULL OR length(email) <= 255));

DROP POLICY IF EXISTS "Anyone can send a contact message" ON public.contact_messages;
CREATE POLICY "Anyone can send a contact message" ON public.contact_messages FOR INSERT TO anon, authenticated
WITH CHECK (length(btrim(name)) BETWEEN 1 AND 200 AND email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND length(email) <= 255
  AND length(btrim(message)) BETWEEN 1 AND 10000 AND status = 'new' AND admin_reply IS NULL AND read_at IS NULL AND replied_at IS NULL);


-- MIGRATION 20261004092507 | portfolio_live_preview_fallback

alter table public.portfolio_projects
  add column if not exists official_domain text,
  add column if not exists live_preview_enabled boolean not null default true,
  add column if not exists fallback_image_url text,
  add column if not exists last_live_preview_url text,
  add column if not exists last_live_preview_at timestamptz,
  add column if not exists live_preview_status text not null default 'pending',
  add column if not exists live_preview_error text,
  add column if not exists live_preview_checked_at timestamptz;

update public.portfolio_projects
set
  official_domain = coalesce(official_domain, url),
  fallback_image_url = coalesce(fallback_image_url, image_url)
where true;

create index if not exists portfolio_projects_live_preview_idx
  on public.portfolio_projects (is_published, live_preview_enabled, live_preview_checked_at);


-- MIGRATION 20261004092515 | portfolio_preview_storage

insert into storage.buckets (id, name, public)
values ('portfolio-previews','portfolio-previews',true)
on conflict (id) do update set public = true;

create extension if not exists pg_cron with schema extensions;
create extension if not exists pg_net with schema extensions;


-- MIGRATION 20261004092532 | schedule_portfolio_preview_refresh

select cron.schedule(
  'refresh-portfolio-previews',
  '*/15 * * * *',
  $job$
    select net.http_post(
      url := 'https://sxsolthkxfavimitoowy.supabase.co/functions/v1/refresh-portfolio-previews',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'apikey', 'sb_publishable_82BDtZZQ9PsDUcIWfKPyrQ_AnRV13rw',
        'Authorization', 'Bearer sb_publishable_82BDtZZQ9PsDUcIWfKPyrQ_AnRV13rw'
      ),
      body := jsonb_build_object('source', 'supabase-cron', 'time', now())
    ) as request_id;
  $job$
);


-- MIGRATION 20261004131511 | automatic_news_related_articles

create extension if not exists pg_trgm with schema extensions;

create index if not exists news_title_fr_trgm_idx
  on public.news using gin (title_fr extensions.gin_trgm_ops);

create or replace function public.find_related_news(
  p_news_id uuid default null,
  p_title text default null,
  p_excerpt text default null,
  p_content text default null,
  p_category text default null,
  p_limit integer default 4
)
returns table (
  id uuid,
  slug text,
  title_fr text,
  excerpt_fr text,
  category text,
  featured_image text,
  images jsonb,
  published_at timestamptz,
  relevance numeric,
  relation_reason text
)
language sql
stable
security definer
set search_path = public, extensions, pg_catalog
as $$
  with source as (
    select
      coalesce(nullif(trim(p_title), ''), n.title_fr) as title,
      coalesce(nullif(trim(p_excerpt), ''), n.excerpt_fr, '') as excerpt,
      coalesce(nullif(trim(p_content), ''), n.content_fr, '') as content,
      coalesce(nullif(trim(p_category), ''), n.category, '') as category
    from public.news n
    where p_news_id is not null
      and n.id = p_news_id

    union all

    select
      coalesce(trim(p_title), '') as title,
      coalesce(trim(p_excerpt), '') as excerpt,
      coalesce(trim(p_content), '') as content,
      coalesce(trim(p_category), '') as category
    where p_news_id is null
  ),
  normalized as (
    select
      title,
      excerpt,
      regexp_replace(content, '<[^>]+>', ' ', 'g') as content,
      category,
      websearch_to_tsquery(
        'french',
        left(trim(title || ' ' || excerpt || ' ' || regexp_replace(content, '<[^>]+>', ' ', 'g')), 1800)
      ) as query
    from source
    limit 1
  ),
  scored as (
    select
      n.id,
      n.slug,
      n.title_fr,
      n.excerpt_fr,
      n.category,
      n.featured_image,
      n.images,
      n.published_at,
      greatest(
        0,
        least(
          1,
          (case
            when nullif(lower(s.category), '') is not null
             and lower(n.category) = lower(s.category)
            then 0.28 else 0
           end)
          +
          least(
            0.42,
            ts_rank_cd(
              setweight(to_tsvector('french', coalesce(n.title_fr, '')), 'A') ||
              setweight(to_tsvector('french', coalesce(n.excerpt_fr, '')), 'B') ||
              setweight(to_tsvector('french', left(regexp_replace(coalesce(n.content_fr, ''), '<[^>]+>', ' ', 'g'), 8000)), 'C'),
              s.query,
              32
            ) * 0.42
          )
          +
          greatest(
            extensions.similarity(lower(coalesce(n.title_fr, '')), lower(coalesce(s.title, ''))) * 0.20,
            extensions.word_similarity(lower(coalesce(s.title, '')), lower(coalesce(n.title_fr, ''))) * 0.20
          )
          +
          greatest(
            extensions.word_similarity(lower(coalesce(s.title || ' ' || s.excerpt, '')), lower(coalesce(n.title_fr || ' ' || n.excerpt_fr, ''))) * 0.10,
            0
          )
        )
      )::numeric(8,5) as relevance
    from public.news n
    cross join normalized s
    where n.is_published = true
      and (p_news_id is null or n.id <> p_news_id)
  )
  select
    id, slug, title_fr, excerpt_fr, category, featured_image, images, published_at,
    relevance,
    case
      when lower(category) = lower((select category from normalized))
       and relevance >= 0.45 then 'Même rubrique et proximité éditoriale'
      when relevance >= 0.45 then 'Forte proximité éditoriale'
      when lower(category) = lower((select category from normalized)) then 'Même rubrique'
      else 'Proximité de sujet'
    end as relation_reason
  from scored
  where relevance >= 0.08
  order by relevance desc, published_at desc nulls last
  limit greatest(1, least(coalesce(p_limit, 4), 8));
$$;

revoke all on function public.find_related_news(uuid,text,text,text,text,integer) from public;
grant execute on function public.find_related_news(uuid,text,text,text,text,integer) to anon, authenticated;


-- MIGRATION 20261004131825 | harden_related_news_rpc
alter function public.find_related_news(uuid,text,text,text,text,integer) security invoker;

-- MIGRATION 20261004134133 | canonical_news_relations_and_editorial_normalization
-- Canonical editorial relationships and URL/category normalization.
-- One source of truth: public.news remains the article source; news_relations stores
-- the automatic editorial links derived from that source.

create table if not exists public.news_relations (
  news_id uuid not null references public.news(id) on delete cascade,
  related_news_id uuid not null references public.news(id) on delete cascade,
  relevance numeric(8,5) not null default 0,
  relation_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (news_id, related_news_id),
  constraint news_relations_distinct check (news_id <> related_news_id)
);

create index if not exists idx_news_relations_related_news_id
  on public.news_relations (related_news_id);

create index if not exists idx_news_relations_relevance
  on public.news_relations (news_id, relevance desc);

alter table public.news_relations enable row level security;

drop policy if exists "Public can read published news relations" on public.news_relations;
create policy "Public can read published news relations"
on public.news_relations
for select
to anon, authenticated
using (
  exists (
    select 1 from public.news n
    where n.id = news_relations.news_id
      and n.is_published = true
  )
  and exists (
    select 1 from public.news n
    where n.id = news_relations.related_news_id
      and n.is_published = true
  )
);

create or replace function public.refresh_news_relations(p_news_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_catalog
as $$
declare
  candidate record;
begin
  if p_news_id is null then
    return;
  end if;

  -- Remove both directions so an edit/unpublish cannot leave stale links.
  delete from public.news_relations
  where news_id = p_news_id
     or related_news_id = p_news_id;

  if not exists (
    select 1 from public.news
    where id = p_news_id and is_published = true
  ) then
    return;
  end if;

  for candidate in
    select *
    from public.find_related_news(
      p_news_id,
      null,
      null,
      null,
      null,
      4
    )
    where relevance >= 0.12
    order by relevance desc, published_at desc nulls last
    limit 4
  loop
    insert into public.news_relations
      (news_id, related_news_id, relevance, relation_reason)
    values
      (p_news_id, candidate.id, candidate.relevance, candidate.relation_reason)
    on conflict (news_id, related_news_id) do update
      set relevance = excluded.relevance,
          relation_reason = excluded.relation_reason,
          updated_at = now();

    -- Keep the relation navigable from both articles.
    insert into public.news_relations
      (news_id, related_news_id, relevance, relation_reason)
    values
      (candidate.id, p_news_id, candidate.relevance, candidate.relation_reason)
    on conflict (news_id, related_news_id) do update
      set relevance = excluded.relevance,
          relation_reason = excluded.relation_reason,
          updated_at = now();
  end loop;
end;
$$;

revoke all on function public.refresh_news_relations(uuid) from public, anon, authenticated;

create or replace function public.handle_news_relations()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, pg_catalog
as $$
begin
  perform public.refresh_news_relations(new.id);
  return new;
end;
$$;

revoke all on function public.handle_news_relations() from public, anon, authenticated;

drop trigger if exists trg_news_relations_sync on public.news;
create trigger trg_news_relations_sync
after insert or update of title_fr, excerpt_fr, content_fr, category, is_published
on public.news
for each row
execute function public.handle_news_relations();

-- Canonical public vocabulary for the existing archive. The articles themselves
-- are preserved; only their internal classification is normalized.
update public.news
set category = case
  when lower(trim(category)) = 'actualites' then 'Projets'
  when lower(trim(category)) = 'entreprise' then 'Entrepreneuriat'
  when lower(trim(category)) = 'technique' then 'Agriculture'
  else category
end
where lower(trim(category)) in ('actualites','entreprise','technique');

-- Existing articles must immediately receive their automatic relations.
do $$
declare r record;
begin
  for r in select id from public.news loop
    perform public.refresh_news_relations(r.id);
  end loop;
end $$;

-- Ensure every existing slug is already compatible with the canonical /new/:slug URL.
do $$
begin
  if exists (
    select 1 from public.news
    where slug is null or slug = '' or slug !~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'
  ) then
    raise exception 'Existing news slugs are not all canonical';
  end if;
end $$;


-- MIGRATION 20261004134427 | canonical_news_slug_normalization
create or replace function public.normalize_news_slug()
returns trigger
language plpgsql
set search_path = public, extensions, pg_catalog
as $$
declare
  base_slug text;
  candidate text;
  suffix integer := 2;
begin
  base_slug := lower(trim(coalesce(nullif(new.slug, ''), new.title_fr)));
  base_slug := extensions.unaccent(base_slug);
  base_slug := regexp_replace(base_slug, '[^a-z0-9]+', '-', 'g');
  base_slug := regexp_replace(base_slug, '(^-|-$)', '', 'g');

  if base_slug = '' then
    raise exception 'Le slug de publication ne peut pas être vide';
  end if;

  candidate := base_slug;
  while exists (
    select 1 from public.news n
    where n.slug = candidate
      and n.id <> coalesce(new.id, '00000000-0000-0000-0000-000000000000'::uuid)
  ) loop
    candidate := base_slug || '-' || suffix;
    suffix := suffix + 1;
  end loop;

  new.slug := candidate;
  return new;
end;
$$;

drop trigger if exists trg_news_slug_normalization on public.news;
create trigger trg_news_slug_normalization
before insert or update of slug, title_fr
on public.news
for each row
execute function public.normalize_news_slug();

revoke all on function public.normalize_news_slug() from public, anon, authenticated;

-- MIGRATION 20261004135542 | refresh_news_relations_on_publish_date
drop trigger if exists trg_news_relations_sync on public.news;
create trigger trg_news_relations_sync
after insert or update of title_fr, excerpt_fr, content_fr, category, is_published, published_at
on public.news
for each row
execute function public.handle_news_relations();

-- MIGRATION 20261004135740 | rebuild_news_relations_after_delete
create or replace function public.handle_news_relations()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, pg_catalog
as $$
declare
  candidate record;
begin
  if tg_op = 'DELETE' then
    -- A deleted article can leave the remaining articles with fewer links.
    -- Rebuild the small editorial relation graph so every surviving article
    -- immediately receives the best available associations again.
    for candidate in
      select id from public.news where is_published = true
    loop
      perform public.refresh_news_relations(candidate.id);
    end loop;
    return old;
  end if;

  perform public.refresh_news_relations(new.id);
  return new;
end;
$$;

revoke all on function public.handle_news_relations() from public, anon, authenticated;

drop trigger if exists trg_news_relations_sync on public.news;
create trigger trg_news_relations_sync
after insert or update of title_fr, excerpt_fr, content_fr, category, is_published, published_at or delete
on public.news
for each row
execute function public.handle_news_relations();

-- MIGRATION 20261004154908 | news_relations_and_localization

alter table public.news
  add column if not exists title_bci text,
  add column if not exists title_dyu text,
  add column if not exists content_bci text,
  add column if not exists content_dyu text,
  add column if not exists excerpt_bci text,
  add column if not exists excerpt_dyu text,
  add column if not exists meta_title text,
  add column if not exists meta_description text,
  add column if not exists focus_keyword text,
  add column if not exists hashtags jsonb not null default '[]'::jsonb,
  add column if not exists editorial_format text,
  add column if not exists editorial_angle text,
  add column if not exists source_urls jsonb not null default '[]'::jsonb;

create or replace function public.refresh_news_relations(p_news_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions, pg_catalog
as $$
declare
  r record;
begin
  delete from public.news_relations
  where news_id = p_news_id or related_news_id = p_news_id;

  if not exists (
    select 1 from public.news
    where id = p_news_id and is_published = true
  ) then
    return;
  end if;

  for r in
    select *
    from public.find_related_news(p_news_id, null, null, null, null, 6)
    where relevance >= 0.12
  loop
    insert into public.news_relations
      (news_id, related_news_id, relevance, relation_reason, created_at, updated_at)
    values
      (p_news_id, r.id, r.relevance, r.relation_reason, now(), now())
    on conflict (news_id, related_news_id) do update set
      relevance = excluded.relevance,
      relation_reason = excluded.relation_reason,
      updated_at = now();

    insert into public.news_relations
      (news_id, related_news_id, relevance, relation_reason, created_at, updated_at)
    values
      (r.id, p_news_id, r.relevance, r.relation_reason, now(), now())
    on conflict (news_id, related_news_id) do update set
      relevance = excluded.relevance,
      relation_reason = excluded.relation_reason,
      updated_at = now();
  end loop;
end;
$$;

create or replace function public.trg_refresh_news_relations()
returns trigger
language plpgsql
security definer
set search_path = public, extensions, pg_catalog
as $$
begin
  perform public.refresh_news_relations(new.id);
  return new;
end;
$$;

drop trigger if exists news_refresh_relations on public.news;
create trigger news_refresh_relations
after insert or update of title_fr, excerpt_fr, content_fr, category, is_published
on public.news
for each row
execute function public.trg_refresh_news_relations();

revoke all on function public.refresh_news_relations(uuid) from public;
grant execute on function public.refresh_news_relations(uuid) to authenticated;

do $$
declare
  n record;
begin
  for n in select id from public.news where is_published = true loop
    perform public.refresh_news_relations(n.id);
  end loop;
end $$;


-- MIGRATION 20261004160512 | coherent_actualites_relations_defaults

drop trigger if exists news_refresh_relations on public.news;
drop function if exists public.trg_refresh_news_relations();

alter table public.news
  alter column author set default 'Inocent KOFFI';

alter table public.news
  alter column category set default 'Décryptage';

update public.news
set category = case
  when lower(trim(category)) = 'actualites' then 'AgriCapital'
  when lower(trim(category)) = 'entreprise' then 'Entrepreneuriat'
  when lower(trim(category)) = 'technique' then 'Agriculture'
  when lower(trim(category)) = 'general' or category is null or trim(category) = '' then 'Décryptage'
  else category
end,
author = case
  when author is null or trim(author) = '' or lower(trim(author)) = 'agricapital' then 'Inocent KOFFI'
  else author
end,
updated_at = now();

update public.news
set slug = 'agricapital-ouvre-bureau-proximite-gonate'
where slug = 'inauguration-bureau-proximite-gonate-dalora';

delete from public.news_relations;
do $$
declare r record;
begin
  for r in select id from public.news where is_published = true loop
    perform public.refresh_news_relations(r.id);
  end loop;
end $$;


-- MIGRATION 20261004160524 | preserve_legacy_news_slug_redirects
create table if not exists public.news_slug_redirects (
  old_slug text primary key,
  news_id uuid not null references public.news(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.news_slug_redirects enable row level security;
drop policy if exists "Public can read news slug redirects" on public.news_slug_redirects;
create policy "Public can read news slug redirects" on public.news_slug_redirects for select to anon, authenticated using (true);
insert into public.news_slug_redirects(old_slug, news_id)
select 'inauguration-bureau-proximite-gonate-dalora', id
from public.news
where slug='agricapital-ouvre-bureau-proximite-gonate'
on conflict (old_slug) do update set news_id=excluded.news_id;

-- MIGRATION 20261004193200 | vitrine_log_retention
DO $$
DECLARE j record;
BEGIN
  FOR j IN SELECT jobid FROM cron.job WHERE jobname='vitrine-log-retention' LOOP
    PERFORM cron.unschedule(j.jobid);
  END LOOP;
END $$;

SELECT cron.schedule(
  'vitrine-log-retention',
  '35 3 * * *',
  $cron$
    DELETE FROM public.page_visits
    WHERE created_at < now() - interval '180 days';

    DELETE FROM public.email_logs
    WHERE created_at < now() - interval '180 days';

    DELETE FROM public.ai_chat_logs
    WHERE created_at < now() - interval '180 days';

    DELETE FROM public.dataroom_access_logs
    WHERE created_at < now() - interval '365 days';

    DELETE FROM public.audit_logs
    WHERE created_at < now() - interval '365 days';
  $cron$
);

-- MIGRATION 20261012175609 | filter_automated_page_visits
CREATE OR REPLACE FUNCTION public.bump_visitor_counters()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  current_week timestamptz := date_trunc('week', now());
BEGIN
  -- Keep historical rows intact, but prevent obvious crawlers and automation
  -- from increasing the legacy public counter on future inserts.
  IF COALESCE(NEW.user_agent, '') ~* '(bot|crawler|spider|headlesschrome|lighthouse|pagespeed|preview|facebookexternalhit|meta-externalagent|whatsapp|telegram|ahrefsbot|bingbot|googlebot|shapbot|reflectionbot|lovableapp|playwright|puppeteer|selenium|cypress|webdriver|curl/|wget/|python-requests|node\.js)' THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.visitor_counters (id, total_visitors, weekly_visitors, week_started_at, updated_at)
  VALUES ('public', 1, 1, current_week, now())
  ON CONFLICT (id) DO UPDATE
  SET total_visitors = public.visitor_counters.total_visitors + 1,
      weekly_visitors = CASE
        WHEN public.visitor_counters.week_started_at < current_week THEN 1
        ELSE public.visitor_counters.weekly_visitors + 1
      END,
      week_started_at = CASE
        WHEN public.visitor_counters.week_started_at < current_week THEN current_week
        ELSE public.visitor_counters.week_started_at
      END,
      updated_at = now();
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261012180341 | filter_suspicious_visitor_signatures
CREATE OR REPLACE FUNCTION public.bump_visitor_counters()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  current_week timestamptz := date_trunc('week', now());
BEGIN
  IF COALESCE(NEW.user_agent, '') ~* '(bot|crawler|spider|headlesschrome|lighthouse|pagespeed|preview|facebookexternalhit|meta-externalagent|whatsapp|telegram|ahrefsbot|bingbot|googlebot|shapbot|reflectionbot|playwright|puppeteer|selenium|cypress|webdriver|curl/|wget/|python-requests|node.js|X11; Linux x86_64.*Chrome/121[.]0[.]0[.]0|Windows NT 10[.]0; Win64; x64.*Chrome/119[.]0[.]0[.]0)' THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.visitor_counters (id, total_visitors, weekly_visitors, week_started_at, updated_at)
  VALUES ('public', 1, 1, current_week, now())
  ON CONFLICT (id) DO UPDATE
  SET total_visitors = public.visitor_counters.total_visitors + 1,
      weekly_visitors = CASE WHEN public.visitor_counters.week_started_at < current_week THEN 1 ELSE public.visitor_counters.weekly_visitors + 1 END,
      week_started_at = CASE WHEN public.visitor_counters.week_started_at < current_week THEN current_week ELSE public.visitor_counters.week_started_at END,
      updated_at = now();
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261012192155 | keep_real_chrome_visits
CREATE OR REPLACE FUNCTION public.bump_visitor_counters()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  current_week timestamptz := date_trunc('week', now());
BEGIN
  -- Keep the existing cumulative history. Exclude only clearly identified
  -- crawlers/automation; do not classify ordinary Chrome versions as bots.
  IF COALESCE(NEW.user_agent, '') ~* '(bot|crawler|spider|headlesschrome|lighthouse|pagespeed|preview|facebookexternalhit|meta-externalagent|whatsapp|telegram|ahrefsbot|bingbot|googlebot|shapbot|reflectionbot|playwright|puppeteer|selenium|cypress|webdriver|curl/|wget/|python-requests|node.js)' THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.visitor_counters (id, total_visitors, weekly_visitors, week_started_at, updated_at)
  VALUES ('public', 1, 1, current_week, now())
  ON CONFLICT (id) DO UPDATE
  SET total_visitors = public.visitor_counters.total_visitors + 1,
      weekly_visitors = CASE
        WHEN public.visitor_counters.week_started_at < current_week THEN 1
        ELSE public.visitor_counters.weekly_visitors + 1
      END,
      week_started_at = CASE
        WHEN public.visitor_counters.week_started_at < current_week THEN current_week
        ELSE public.visitor_counters.week_started_at
      END,
      updated_at = now();
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261012193743 | atomic_page_visit_deduplication
CREATE OR REPLACE FUNCTION public.record_page_visit_deduplicated(
  p_page_path text,
  p_visitor_id text,
  p_user_agent text DEFAULT NULL,
  p_referrer text DEFAULT NULL,
  p_country_code text DEFAULT NULL,
  p_country text DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_region text DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF COALESCE(p_page_path, '') = '' OR COALESCE(p_visitor_id, '') = '' THEN
    RAISE EXCEPTION 'page_path and visitor_id are required';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_visitor_id || '|' || p_page_path, 0));

  IF EXISTS (
    SELECT 1 FROM public.page_visits
    WHERE visitor_id = p_visitor_id
      AND page_path = p_page_path
      AND created_at >= now() - interval '30 minutes'
  ) THEN
    RETURN false;
  END IF;

  INSERT INTO public.page_visits (
    page_path, visitor_id, user_agent, referrer,
    country_code, country, city, region
  ) VALUES (
    p_page_path, p_visitor_id, p_user_agent, p_referrer,
    p_country_code, p_country, p_city, p_region
  );

  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION public.record_page_visit_deduplicated(text,text,text,text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_page_visit_deduplicated(text,text,text,text,text,text,text,text) TO service_role;

-- MIGRATION 20261013214221 | deduplicate_public_visitor_sessions
CREATE OR REPLACE FUNCTION public.bump_visitor_counters()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  current_week timestamptz := date_trunc('week', now());
BEGIN
  -- Preserve the existing public counter, but do not increment it for known automation.
  IF COALESCE(NEW.user_agent, '') ~* '(bot|crawler|spider|headlesschrome|lighthouse|pagespeed|preview|facebookexternalhit|meta-externalagent|whatsapp|telegram|ahrefsbot|bingbot|googlebot|shapbot|reflectionbot|playwright|puppeteer|selenium|cypress|webdriver|curl/|wget/|python-requests|node.js)' THEN
    RETURN NEW;
  END IF;

  -- Count one browser visit/session, not every route/page insertion.
  -- page_visits remains an event history; duplicate rows are retained for analytics.
  IF NEW.visitor_id IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.page_visits pv
    WHERE pv.visitor_id = NEW.visitor_id
      AND pv.created_at < NEW.created_at
      AND pv.created_at >= NEW.created_at - interval '30 minutes'
  ) THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.visitor_counters (id, total_visitors, weekly_visitors, week_started_at, updated_at)
  VALUES ('public', 1, 1, current_week, now())
  ON CONFLICT (id) DO UPDATE
  SET total_visitors = public.visitor_counters.total_visitors + 1,
      weekly_visitors = CASE
        WHEN public.visitor_counters.week_started_at < current_week THEN 1
        ELSE public.visitor_counters.weekly_visitors + 1
      END,
      week_started_at = CASE
        WHEN public.visitor_counters.week_started_at < current_week THEN current_week
        ELSE public.visitor_counters.week_started_at
      END,
      updated_at = now();
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261021072239 | admin_hero_gallery_media
ALTER TABLE public.site_media
  ADD COLUMN IF NOT EXISTS storage_path text,
  ADD COLUMN IF NOT EXISTS is_archived boolean NOT NULL DEFAULT false;

CREATE INDEX IF NOT EXISTS site_media_category_visibility_created_idx
  ON public.site_media (category, is_active, is_archived, created_at DESC);

INSERT INTO storage.buckets (id, name, public)
VALUES ('media', 'media', true)
ON CONFLICT (id) DO UPDATE SET public = true;

DROP POLICY IF EXISTS "public_read_site_media_bucket" ON storage.objects;
CREATE POLICY "public_read_site_media_bucket"
  ON storage.objects FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'media');

DROP POLICY IF EXISTS "admin_insert_site_media_bucket" ON storage.objects;
CREATE POLICY "admin_insert_site_media_bucket"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (bucket_id = 'media' AND public.is_admin());

DROP POLICY IF EXISTS "admin_update_site_media_bucket" ON storage.objects;
CREATE POLICY "admin_update_site_media_bucket"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (bucket_id = 'media' AND public.is_admin())
  WITH CHECK (bucket_id = 'media' AND public.is_admin());

DROP POLICY IF EXISTS "admin_delete_site_media_bucket" ON storage.objects;
CREATE POLICY "admin_delete_site_media_bucket"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (bucket_id = 'media' AND public.is_admin());

