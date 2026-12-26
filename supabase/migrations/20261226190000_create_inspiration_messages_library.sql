create table if not exists public.inspiration_messages (
 id uuid primary key default gen_random_uuid(),
 category text not null check(category in ('Foi chrétienne','Réussite & excellence','Développement personnel','Philanthropie & humanisme','Entrepreneuriat & leadership','Agriculture & vision','Encouragements & félicitations','Philosophie & sagesse')),
 content text not null check(length(btrim(content)) between 12 and 700),
 attribution text not null default 'AgriCapital',
 source_reference text, source_url text,
 content_kind text not null default 'editorial' check(content_kind in ('editorial','quotation','scripture')),
 is_verified boolean not null default false, is_active boolean not null default true,
 pinned_until timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists inspiration_messages_rotation_idx on public.inspiration_messages(is_active,category,created_at desc);
alter table public.inspiration_messages enable row level security;
drop policy if exists "Authenticated users can read active inspiration messages" on public.inspiration_messages;
create policy "Authenticated users can read active inspiration messages" on public.inspiration_messages for select to authenticated using(is_active=true);
grant select on public.inspiration_messages to authenticated;
insert into public.inspiration_messages(category,content,attribution,source_reference,content_kind,is_verified,is_active) values
('Foi chrétienne','Confie-toi en l’Éternel de tout ton cœur, et ne t’appuie pas sur ta sagesse.','Bible — Louis Segond','Proverbes 3:5','scripture',true,true),
('Foi chrétienne','Je puis tout par celui qui me fortifie.','Bible — Louis Segond','Philippiens 4:13','scripture',true,true),
('Foi chrétienne','Que tout ce que vous faites se fasse avec amour.','Bible — Louis Segond','1 Corinthiens 16:14','scripture',true,true),
('Réussite & excellence','La constance transforme les petites actions quotidiennes en progrès durables.','AgriCapital',null,'editorial',true,true),
('Développement personnel','La discipline donne une direction à l’effort, même lorsque la motivation faiblit.','AgriCapital',null,'editorial',true,true),
('Philanthropie & humanisme','La réussite prend une dimension plus grande lorsqu’elle améliore aussi la vie des autres.','AgriCapital',null,'editorial',true,true),
('Entrepreneuriat & leadership','Une vision utile se reconnaît aux décisions concrètes qui la font avancer.','AgriCapital',null,'editorial',true,true),
('Agriculture & vision','La terre enseigne la patience : les résultats durables se préparent bien avant la récolte.','AgriCapital',null,'editorial',true,true),
('Encouragements & félicitations','Chaque étape franchie avec sérieux mérite d’être reconnue. Continuez à construire.','AgriCapital',null,'editorial',true,true),
('Philosophie & sagesse','Avant de chercher à aller vite, assurons-nous de savoir où nous voulons aller.','AgriCapital',null,'editorial',true,true),
('Réussite & excellence','L’excellence n’est pas un geste isolé : elle se construit dans la qualité répétée du travail.','AgriCapital',null,'editorial',true,true),
('Développement personnel','Apprendre, corriger, recommencer : progresser demande du courage et de l’humilité.','AgriCapital',null,'editorial',true,true)
on conflict do nothing;