-- Indicateur temporaire « écrit… » : seuls les deux membres du match peuvent publier/recevoir l'événement.
-- Aucun texte, brouillon ou contenu de frappe n'est transmis ni stocké.
drop policy if exists chat_typing_members_read on realtime.messages;
create policy chat_typing_members_read on realtime.messages
  for select to authenticated using (
    extension = 'broadcast'
    and (select realtime.topic()) like 'chat-typing:%'
    and exists (
      select 1 from public.matches m
      where m.id::text = split_part((select realtime.topic()), ':', 2)
        and auth.uid() in (m.user_a, m.user_b)
        and m.ended_at is null
        and not public.blocked_between(m.user_a, m.user_b)
    )
  );

drop policy if exists chat_typing_members_send on realtime.messages;
create policy chat_typing_members_send on realtime.messages
  for insert to authenticated with check (
    extension = 'broadcast'
    and (select realtime.topic()) like 'chat-typing:%'
    and exists (
      select 1 from public.matches m
      where m.id::text = split_part((select realtime.topic()), ':', 2)
        and auth.uid() in (m.user_a, m.user_b)
        and m.ended_at is null
        and not public.blocked_between(m.user_a, m.user_b)
    )
  );
