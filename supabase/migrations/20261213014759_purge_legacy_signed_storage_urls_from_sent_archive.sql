update public.mail_scheduled_messages
set html_body = regexp_replace(
  regexp_replace(
    regexp_replace(coalesce(html_body,''),
      '(?is)<a[^>]+href="https://rfzfsmpsuempafhkqhra\\.supabase\\.co/storage/v1/object/sign/[^"]+"[^>]*>.*?</a>(\\s*<span[^>]*>.*?</span>)?',
      '',
      'g'),
    '(?is)<p[^>]*>[^<]*Les fichiers sont hébergés de manière sécurisée\\. Les liens sont temporaires\\.</p>',
    '',
    'g'),
  '(?is)<ul[^>]*>\\s*</ul>',
  '',
  'g'),
  updated_at=now()
where id='ae50944b-51a6-4121-afab-5fd06ad988ab';
