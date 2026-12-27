alter table public.conventions_foncieres add column if not exists mode_signature text not null default 'physique' check (mode_signature in ('physique','electronique'));
