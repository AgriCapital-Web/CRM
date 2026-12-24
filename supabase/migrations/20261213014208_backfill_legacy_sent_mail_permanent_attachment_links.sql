with target as materialized (
  select id, owner_user_id, mailbox_id, html_body, text_body
  from public.mail_scheduled_messages
  where id = 'ae50944b-51a6-4121-afab-5fd06ad988ab' and status = 'sent'
), source_files as materialized (
  select t.owner_user_id, t.mailbox_id, a.value as attachment, a.ordinality
  from target t
  cross join lateral jsonb_array_elements(coalesce((select attachments from public.mail_scheduled_messages where id=t.id),'[]'::jsonb)) with ordinality a(value, ordinality)
  where a.value ? 'storagePath'
    and coalesce(a.value->>'filename','') <> 'photo-pofil-agicapital'
    and exists (select 1 from storage.objects o where o.bucket_id='mail-attachments' and o.name=a.value->>'storagePath')
), tokens as materialized (
  select *, translate(rtrim(encode(gen_random_bytes(32),'base64'),'='),'+/','-_') as token
  from source_files
), inserted as (
  insert into public.mail_attachment_shares(token_hash,owner_user_id,mailbox_id,storage_path,filename,content_type,file_size)
  select encode(digest(convert_to(token,'UTF8'),'sha256'),'hex'), owner_user_id, mailbox_id,
    attachment->>'storagePath', attachment->>'filename', attachment->>'contentType',
    coalesce((attachment->>'size')::bigint,0)
  from tokens
  returning storage_path, filename
), attachment_update as (
  select jsonb_agg(
    case when coalesce(a.value->>'filename','')='photo-pofil-agicapital' then null
      when t.token is not null then (a.value - 'contentBase64' - 'signedUrl' - 'downloadUrl') || jsonb_build_object('shareUrl','https://app.agricapital.ci/fichiers/'||t.token)
      else a.value - 'contentBase64' - 'signedUrl' - 'downloadUrl'
    end order by a.ordinality
  ) filter (where coalesce(a.value->>'filename','')<>'photo-pofil-agicapital') as attachments,
  string_agg('<li><a href="https://app.agricapital.ci/fichiers/'||t.token||'">'||
    replace(replace(replace(coalesce(t.attachment->>'filename','Fichier'),'&','&amp;'),'<','&lt;'),'"','&quot;')||
    '</a></li>','' order by t.ordinality) as links
  from target x
  cross join lateral jsonb_array_elements((select attachments from public.mail_scheduled_messages where id=x.id)) with ordinality a(value,ordinality)
  left join tokens t on t.attachment->>'storagePath'=a.value->>'storagePath'
)
update public.mail_scheduled_messages m
set attachments=u.attachments,
    html_body=coalesce(m.html_body,'')||'<div style="margin-top:20px;padding:14px;border:1px solid #d9e3dc;border-radius:8px"><p style="font-weight:600">Accès permanent aux documents</p><ul>'||coalesce(u.links,'')||'</ul></div>',
    text_body=coalesce(m.text_body,'')||E'\n\nACCÈS PERMANENT AUX DOCUMENTS\n'||coalesce((select string_agg(t.attachment->>'filename'||': https://app.agricapital.ci/fichiers/'||t.token,E'\n' order by t.ordinality) from tokens t),''),
    updated_at=now()
from attachment_update u
where m.id='ae50944b-51a6-4121-afab-5fd06ad988ab';
