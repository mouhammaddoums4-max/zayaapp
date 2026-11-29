-- Keep internal configuration helpers private while preventing unrelated Storage
-- uploads from evaluating the chat-media policy branch.

create or replace function public.can_upload_chat_media() returns boolean
language sql stable security definer set search_path = public as $function$
  select public.cfg_bool('chat_media_enabled', false)
    and (select count(*) from storage.objects o
         where o.bucket_id = 'chat-media' and o.owner_id = auth.uid()::text
           and o.created_at > now() - interval '1 minute') < public.cfg_int('message_rate_per_minute', 20);
$function$;

revoke execute on function public.can_upload_chat_media() from public, anon;
grant execute on function public.can_upload_chat_media() to authenticated;

drop policy if exists chat_media_upload_match_member on storage.objects;
create policy chat_media_upload_match_member on storage.objects
  for insert to authenticated with check (
    case when bucket_id = 'chat-media' then
      cardinality(storage.foldername(name)) = 2
      and (storage.foldername(name))[2] = auth.uid()::text
      and exists (
        select 1 from public.matches m where m.id::text = (storage.foldername(name))[1]
          and auth.uid() in (m.user_a, m.user_b) and m.ended_at is null
          and not public.blocked_between(m.user_a, m.user_b)
      )
      and exists (select 1 from public.profiles p where p.id = auth.uid() and p.status = 'active')
      and public.can_upload_chat_media()
    else false end
  );
