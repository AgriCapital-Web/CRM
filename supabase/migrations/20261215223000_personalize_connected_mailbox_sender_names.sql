update public.mailbox_connections
set display_name = 'Larissa KONAN',
    signature_name = 'Larissa KONAN',
    signature_position = 'Relations Clients & Support',
    signature_phone = '+225 05 46 94 79 24',
    signature_email = 'larissa.konan@agricapital.ci',
    updated_at = now()
where lower(email_address) = 'larissa.konan@agricapital.ci';

update public.mailbox_connections
set display_name = 'Inocent KOFFI',
    signature_name = 'Inocent KOFFI',
    signature_position = 'Gérant',
    signature_phone = '+225 07 59 56 60 87',
    signature_email = 'inocent.koffi@agricapital.ci',
    updated_at = now()
where lower(email_address) = 'inocent.koffi@agricapital.ci';

update public.mailbox_connections
set display_name = 'Pierre KOFFI',
    signature_name = 'Pierre KOFFI',
    signature_position = 'Responsable des opérations et du foncier',
    signature_phone = '+225 07 09 45 59 49',
    signature_email = 'pierre.koffi@agricapital.ci',
    updated_at = now()
where lower(email_address) = 'pierre.koffi@agricapital.ci';
