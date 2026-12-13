update public.mail_scheduled_messages m
set attachments = (
  select coalesce(jsonb_agg(a.value order by a.ordinality),'[]'::jsonb)
  from jsonb_array_elements(coalesce(m.attachments,'[]'::jsonb)) with ordinality a(value,ordinality)
  where lower(coalesce(a.value->>'filename','')) not like '%photo%profil%'
    and lower(coalesce(a.value->>'cid','')) <> 'agricapital-profile-photo'
),
html_body = regexp_replace(coalesce(m.html_body,''), '<img[^>]+(agricapital-profile-photo|photos-profils)[^>]*>', '', 'gi'),
updated_at = now()
where m.status='sent'
  and exists (
    select 1 from jsonb_array_elements(coalesce(m.attachments,'[]'::jsonb)) a
    where lower(coalesce(a->>'filename','')) like '%photo%profil%'
       or lower(coalesce(a->>'cid',''))='agricapital-profile-photo'
  );
