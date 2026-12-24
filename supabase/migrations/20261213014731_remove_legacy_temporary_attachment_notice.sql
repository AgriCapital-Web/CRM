update public.mail_scheduled_messages
set html_body = regexp_replace(
  html_body,
  '(?is)<div style="margin-top:24px;padding:14px 16px;border:1px solid #d9e3dc;border-radius:10px;background:#f7faf8">.*?Les fichiers sont hébergés de manière sécurisée\. Les liens sont temporaires\.</p></div>',
  '',
  'g'
),
updated_at = now()
where id='ae50944b-51a6-4121-afab-5fd06ad988ab'
  and html_body ilike '%liens sont temporaires%';
