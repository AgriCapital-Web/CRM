drop policy if exists portail_messages_owner_write on public.portail_messages;

create policy portail_messages_owner_write
on public.portail_messages
for insert
to authenticated
with check (
  auteur_type = 'client'
  and auteur_user_id = (select auth.uid())
  and exists (
    select 1 from public.clients s
    where s.id = portail_messages.client_id
      and s.user_id = (select auth.uid())
  )
);