update public.mail_scheduled_messages
set html_body = replace(
  regexp_replace(
    html_body,
    'href='||chr(34)||'https://rfzfsmpsuempafhkqhra[.]supabase[.]co/storage/v1/object/sign/[^'||chr(34)||']*'||chr(34),
    'href='||chr(34)||'#'||chr(34),
    'gi'
  ),
  'Les fichiers sont hébergés de manière sécurisée. Les liens sont temporaires.',
  ''
),
updated_at=now()
where id='ae50944b-51a6-4121-afab-5fd06ad988ab';
