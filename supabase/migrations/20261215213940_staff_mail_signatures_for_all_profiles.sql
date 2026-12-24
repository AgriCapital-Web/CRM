alter table public.profiles
  add column if not exists mail_signature_name text,
  add column if not exists mail_signature_position text,
  add column if not exists mail_signature_phone text,
  add column if not exists mail_signature_email text;

update public.profiles
set mail_signature_name = 'Larissa KONAN',
    mail_signature_position = 'Relations Clients & Support',
    mail_signature_phone = '+225 05 46 94 79 24',
    mail_signature_email = 'larissa.konan@agricapital.ci',
    adresse_mail_secondaire = 'konan.lari04@gmail.com',
    mail_reply_subject = 'Re: {objet}',
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'larissa.konan@agricapital.ci';

update public.profiles
set mail_signature_name = 'Stéphane DIDO',
    mail_signature_position = 'Chargé commercial et du développement du portefeuille',
    mail_signature_phone = '+225 05 04 07 07 56',
    mail_signature_email = 'eric.dido@agricapital.ci',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'eric.dido@agricapital.ci';

update public.profiles
set mail_signature_name = 'Pierre KOFFI',
    mail_signature_position = 'Responsable des opérations et du foncier',
    mail_signature_phone = '+225 07 09 45 59 49',
    mail_signature_email = 'pierre.koffi@agricapital.ci',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'pierre.koffi@agricapital.ci';

update public.profiles
set mail_signature_name = 'Inocent KOFFI',
    mail_signature_position = 'Gérant',
    mail_signature_phone = '+225 07 59 56 60 87',
    mail_signature_email = 'inocent.koffi@agricapital.ci',
    mail_reply_subject = coalesce(nullif(mail_reply_subject,''), 'Re: {objet}'),
    mail_reply_body = E'Bonjour,\n\nMerci pour votre message. J’en confirme la bonne réception et reviendrai vers vous dans les meilleurs délais.\n\nCordialement,'
where lower(coalesce(email,'')) = 'inocent.koffi@agricapital.ci';
