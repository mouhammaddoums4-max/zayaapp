-- ZAYA — MISE À JOUR : migration 0137 (photos empilées dans les messages).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.messages') is null or to_regclass('public.app_config') is null then raise exception 'La base ZAYA doit etre installee avant cette mise a jour.'; end if;
  if to_regprocedure('public.submit_chat_media(uuid,text,text,text)') is null then raise exception 'La migration 0126 (livraison immédiate des médias de conversation) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0137_chat_photo_stacks.sql
do $zaya$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'media_group_id') and to_regprocedure('public.submit_chat_media(uuid,text,text,text,uuid)') is not null then
    raise notice '0137_chat_photo_stacks : déjà présente, ignorée';
  else
    execute $m0137$
insert into public.app_config (key, value, description, is_public) values
  ('chat_media_max_files', '10', 'Nombre maximal de médias dans un envoi groupé de messagerie', true)
on conflict (key) do nothing;

alter table public.messages add column media_group_id uuid;
alter table public.messages add constraint messages_media_group_check check (
  media_group_id is null or (message_kind = 'media' and media_mime_type like 'image/%')
);
create index messages_media_group_idx on public.messages (match_id, media_group_id, sender_id)
  where media_group_id is not null;

drop function public.submit_chat_media(uuid, text, text, text);

create function public.submit_chat_media(
  p_match uuid,
  p_storage_path text,
  p_file_name text,
  p_mime_type text,
  p_media_group_id uuid
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_match public.matches;
  v_size bigint;
  v_message uuid;
  v_group_count int;
  v_max_size bigint := least(public.cfg_int('chat_media_max_size_bytes', 10485760), 10485760);
  v_max_files int := greatest(least(public.cfg_int('chat_media_max_files', 10), 10), 1);
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.cfg_bool('chat_media_enabled', false) then raise exception 'MEDIA_DISABLED'; end if;
  if p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 180
    or p_file_name ~ '[/\\]' then raise exception 'INVALID_MEDIA_NAME'; end if;
  if p_mime_type not in (
    'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
    'video/mp4', 'video/quicktime'
  ) then raise exception 'INVALID_MEDIA_TYPE'; end if;
  if not (
    (p_mime_type = 'image/jpeg' and p_file_name ~* '\.(jpe?g)$') or
    (p_mime_type = 'image/png' and p_file_name ~* '\.png$') or
    (p_mime_type = 'image/webp' and p_file_name ~* '\.webp$') or
    (p_mime_type = 'image/heic' and p_file_name ~* '\.heic$') or
    (p_mime_type = 'image/heif' and p_file_name ~* '\.heif$') or
    (p_mime_type = 'video/mp4' and p_file_name ~* '\.mp4$') or
    (p_mime_type = 'video/quicktime' and p_file_name ~* '\.mov$')
  ) then raise exception 'MEDIA_EXTENSION_MISMATCH'; end if;
  if p_media_group_id is not null and p_mime_type not like 'image/%' then
    raise exception 'INVALID_MEDIA_GROUP';
  end if;

  select * into v_match from public.matches where id = p_match and v_me in (user_a, user_b);
  if not found or v_match.ended_at is not null or public.blocked_between(v_match.user_a, v_match.user_b) then
    raise exception 'MATCH_ENDED';
  end if;
  if not exists (select 1 from public.profiles where id = v_me and status = 'active') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not public.conversation_slot_available(v_me, p_match) then
    return jsonb_build_object('status', 'active_limit', 'limit', public.active_conversations_limit(v_me));
  end if;
  if (select count(*) from public.messages where sender_id = v_me and created_at > now() - interval '1 minute')
       + (select count(*) from public.chat_media_submissions where sender_id = v_me and submitted_at > now() - interval '1 minute')
     >= public.cfg_int('message_rate_per_minute', 20) then raise exception 'MESSAGE_RATE_LIMITED'; end if;
  if p_media_group_id is not null then
    select count(*) into v_group_count from public.messages
      where media_group_id = p_media_group_id and sender_id = v_me and match_id = p_match;
    if v_group_count >= v_max_files then raise exception 'MEDIA_GROUP_LIMIT'; end if;
  end if;
  if p_storage_path is null or p_storage_path !~ ('^' || p_match::text || '/' || v_me::text || '/[0-9]+\.[a-z0-9]{1,8}$') then
    raise exception 'INVALID_MEDIA_PATH';
  end if;
  select coalesce((o.metadata->>'size')::bigint, 0) into v_size from storage.objects o
    where o.bucket_id = 'chat-media' and o.name = p_storage_path and o.owner_id = v_me::text
      and o.metadata->>'mimetype' = p_mime_type;
  if not found or v_size < 1 or v_size > v_max_size then raise exception 'INVALID_MEDIA_FILE'; end if;

  insert into public.messages(
    match_id, sender_id, body, message_kind, media_path, media_mime_type, media_file_name, media_group_id
  ) values (
    p_match, v_me, case when p_mime_type like 'image/%' then 'Photo' else 'Vidéo' end,
    'media', p_storage_path, p_mime_type, btrim(p_file_name), p_media_group_id
  ) returning id into v_message;
  return jsonb_build_object('status', 'sent', 'message_id', v_message);
end;
$$;
revoke execute on function public.submit_chat_media(uuid, text, text, text, uuid) from public, anon;
grant execute on function public.submit_chat_media(uuid, text, text, text, uuid) to authenticated;

create function public.submit_chat_media(p_match uuid, p_storage_path text, p_file_name text, p_mime_type text)
returns jsonb language sql security definer set search_path = public as $$
  select public.submit_chat_media(p_match, p_storage_path, p_file_name, p_mime_type, null::uuid);
$$;
revoke execute on function public.submit_chat_media(uuid, text, text, text) from public, anon;
grant execute on function public.submit_chat_media(uuid, text, text, text) to authenticated;
$m0137$;
    raise notice '0137_chat_photo_stacks : appliquée';
  end if;
end $zaya$;

commit;
