alter table public.profiles
  add column if not exists mail_reply_subject text,
  add column if not exists mail_reply_body text;

update public.profiles
set adresse_mail_secondaire = 'konan.lari04@gmail.com',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = coalesce(nullif(mail_reply_body,''), 'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,')
where lower(coalesce(nom_complet,'')) like '%larissa%';

update public.profiles
set mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = coalesce(nullif(mail_reply_body,''), 'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,')
where lower(coalesce(email,'')) in ('inocent.koffi@agricapital.ci','eric.dido@agricapital.ci','pierre.koffi@agricapital.ci');
