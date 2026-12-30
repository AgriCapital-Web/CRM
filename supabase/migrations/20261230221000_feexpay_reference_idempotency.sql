begin;
alter table public.feexpay_events drop constraint if exists feexpay_events_reference_status_key;
create unique index if not exists feexpay_events_reference_uidx on public.feexpay_events(reference);
commit;
