-- Position partagée à la demande, visible uniquement dans la conversation privée du match.
-- Les coordonnées ne sont ni ajoutées au profil ni utilisées par la recherche.
insert into public.app_config (key, value, description, is_public) values
  ('chat_location_enabled', 'true', 'Autoriser le partage ponctuel de position dans les conversations', true)
on conflict (key) do nothing;

alter table public.messages
  add column location_latitude double precision,
  add column location_longitude double precision;

alter table public.messages drop constraint messages_kind_check;
alter table public.messages add constraint messages_kind_check
  check (message_kind in ('text', 'voice', 'sticker', 'media', 'location'));

alter table public.messages drop constraint messages_media_payload_check;
alter table public.messages add constraint messages_media_payload_check check (
  (message_kind = 'text' and media_path is null and media_duration_seconds is null and sticker_id is null
    and media_mime_type is null and media_file_name is null and location_latitude is null and location_longitude is null)
  or (message_kind = 'voice' and media_path is not null and media_duration_seconds between 1 and 60 and sticker_id is null
    and media_mime_type is null and media_file_name is null and location_latitude is null and location_longitude is null)
  or (message_kind = 'sticker' and media_path is null and media_duration_seconds is null
    and sticker_id in ('heart_bounce', 'laugh_shake', 'kiss_pulse', 'hug_squeeze', 'party_spin', 'prayer_bounce',
      'rose_sway', 'fire_flicker') and media_mime_type is null and media_file_name is null
    and location_latitude is null and location_longitude is null)
  or (message_kind = 'media' and media_path is not null and media_duration_seconds is null and sticker_id is null
    and media_mime_type in ('image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
      'video/mp4', 'video/quicktime') and media_file_name is not null and char_length(media_file_name) between 1 and 180
    and location_latitude is null and location_longitude is null)
  or (message_kind = 'location' and media_path is null and media_duration_seconds is null and sticker_id is null
    and media_mime_type is null and media_file_name is null and location_latitude between -90 and 90
    and location_longitude between -180 and 180)
);

-- Le stockage refuse également les documents bureautiques et fichiers texte, même pour un client modifié.
update storage.buckets set allowed_mime_types = array[
  'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif', 'video/mp4', 'video/quicktime'
] where id = 'chat-media';

create function public.enforce_chat_media_types() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.mime_type not in ('image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
      'video/mp4', 'video/quicktime') then
    raise exception 'INVALID_MEDIA_TYPE';
  end if;
  if not (
    (new.mime_type = 'image/jpeg' and new.file_name ~* '\.(jpe?g)$') or
    (new.mime_type = 'image/png' and new.file_name ~* '\.png$') or
    (new.mime_type = 'image/webp' and new.file_name ~* '\.webp$') or
    (new.mime_type = 'image/heic' and new.file_name ~* '\.heic$') or
    (new.mime_type = 'image/heif' and new.file_name ~* '\.heif$') or
    (new.mime_type = 'video/mp4' and new.file_name ~* '\.mp4$') or
    (new.mime_type = 'video/quicktime' and new.file_name ~* '\.mov$')
  ) then
    raise exception 'MEDIA_EXTENSION_MISMATCH';
  end if;
  return new;
end;
$$;
create trigger chat_media_submissions_media_only
  before insert on public.chat_media_submissions
  for each row execute function public.enforce_chat_media_types();

create function public.send_chat_location(p_match uuid, p_latitude double precision, p_longitude double precision)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_match public.matches;
  v_message uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('chat_location_enabled', false) then raise exception 'LOCATION_DISABLED'; end if;
  if p_latitude is null or p_longitude is null or p_latitude not between -90 and 90
    or p_longitude not between -180 and 180 then raise exception 'INVALID_LOCATION'; end if;

  select * into v_match from public.matches where id = p_match and v_me in (user_a, user_b);
  if not found or v_match.ended_at is not null or blocked_between(v_match.user_a, v_match.user_b) then
    raise exception 'MATCH_ENDED';
  end if;
  if not exists (select 1 from public.profiles where id = v_me and status = 'active') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not conversation_slot_available(v_me, p_match) then
    return jsonb_build_object('status', 'active_limit', 'limit', active_conversations_limit(v_me));
  end if;
  if (select count(*) from public.messages where sender_id = v_me
      and created_at > now() - interval '1 minute') >= cfg_int('message_rate_per_minute', 20) then
    raise exception 'MESSAGE_RATE_LIMITED';
  end if;

  insert into public.messages(match_id, sender_id, body, message_kind, location_latitude, location_longitude)
    values (p_match, v_me, 'Position partagée', 'location', p_latitude, p_longitude)
    returning id into v_message;
  return jsonb_build_object('status', 'sent', 'message_id', v_message);
end;
$$;
revoke execute on function public.send_chat_location(uuid, double precision, double precision) from public, anon;
grant execute on function public.send_chat_location(uuid, double precision, double precision) to authenticated;
