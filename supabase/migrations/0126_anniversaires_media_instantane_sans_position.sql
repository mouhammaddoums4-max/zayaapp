-- 0126 — Anniversaires opt-in, livraison immédiate des médias de conversation et retrait du partage de position.

alter table public.profiles
  add column birthday_sharing_enabled boolean not null default false;

create index profiles_birthday_sharing_idx
  on public.profiles ((extract(month from birth_date)), (extract(day from birth_date)))
  where birthday_sharing_enabled and status = 'active' and birth_date is not null;

insert into public.app_config (key, value, description, is_public) values
  ('chat_media_review_required', 'false'::jsonb,
   'Les photos et vidéos de messagerie sont livrées immédiatement après validation technique', true),
  ('chat_location_enabled', 'false'::jsonb,
   'Le partage de position dans les conversations est désactivé', false)
on conflict (key) do update set value = excluded.value, description = excluded.description;

create table public.birthday_notification_deliveries (
  celebrating_user uuid not null references public.profiles(id) on delete cascade,
  recipient_user uuid not null references public.profiles(id) on delete cascade,
  match_id uuid not null references public.matches(id) on delete cascade,
  birthday_on date not null,
  delivered_at timestamptz not null default now(),
  primary key (celebrating_user, recipient_user, birthday_on),
  check (celebrating_user <> recipient_user)
);
revoke all on public.birthday_notification_deliveries from public, anon, authenticated;

alter table public.member_signals drop constraint if exists member_signals_kind_check;
alter table public.member_signals add constraint member_signals_kind_check
  check (kind in ('like', 'match', 'message', 'photo', 'premium', 'profile', 'visit', 'wallet',
                  'verification', 'flower', 'call', 'call_update', 'birthday'));

alter table public.member_notifications drop constraint if exists member_notifications_kind_check;
alter table public.member_notifications add constraint member_notifications_kind_check
  check (kind in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call', 'birthday'));

alter table public.member_notification_preferences
  alter column categories set default
    '{"message":true,"match":true,"like":true,"visit":true,"premium":true,"verification":true,"birthday":true}'::jsonb;
update public.member_notification_preferences
set categories = categories || '{"birthday":true}'::jsonb
where not (categories ? 'birthday');

create or replace function public.save_my_notification_preferences(p_push_enabled boolean, p_categories jsonb)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_allowed text[] := array['message','match','like','visit','premium','verification','birthday'];
  v_count int;
  v_invalid int;
  v_preferences public.member_notification_preferences;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_push_enabled is null or jsonb_typeof(p_categories) <> 'object' then
    raise exception 'INVALID_NOTIFICATION_PREFERENCES';
  end if;
  select count(*), count(*) filter (where key <> all(v_allowed) or jsonb_typeof(value) <> 'boolean')
    into v_count, v_invalid from jsonb_each(p_categories);
  if v_count <> cardinality(v_allowed) or v_invalid <> 0 or not (p_categories ?& v_allowed) then
    raise exception 'INVALID_NOTIFICATION_PREFERENCES';
  end if;
  insert into public.member_notification_preferences(user_id, push_enabled, categories, updated_at)
    values (v_me, p_push_enabled, p_categories, now())
    on conflict (user_id) do update set push_enabled = excluded.push_enabled,
      categories = excluded.categories, updated_at = excluded.updated_at;
  select * into v_preferences from public.member_notification_preferences where user_id = v_me;
  return jsonb_build_object('push_enabled', v_preferences.push_enabled, 'categories', v_preferences.categories);
end;
$$;
revoke execute on function public.save_my_notification_preferences(boolean, jsonb) from public, anon;
grant execute on function public.save_my_notification_preferences(boolean, jsonb) to authenticated;

create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call', 'birthday')
     or not exists (select 1 from public.profiles where id = new.user_id) then
    return null;
  end if;
  update public.member_notifications set count = count + 1, updated_at = now()
  where id = (
    select n.id from public.member_notifications n
    where n.user_id = new.user_id and n.kind = new.kind and n.read_at is null
      and n.actor_id is not distinct from new.actor_id
      and n.entity_id is not distinct from new.entity_id
      and n.updated_at > now() - make_interval(hours => public.cfg_int('notifications_group_hours', 12))
    order by n.updated_at desc limit 1
  );
  if not found then
    insert into public.member_notifications (user_id, kind, actor_id, entity_id)
      values (new.user_id, new.kind, new.actor_id, new.entity_id);
  end if;
  delete from public.member_notifications
  where user_id = new.user_id
    and updated_at < now() - make_interval(days => public.cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;

create or replace function public.require_discoverable_action_member() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_member uuid := nullif(to_jsonb(new) ->> tg_argv[0], '')::uuid;
  v_is_staff boolean := public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]);
  v_is_chat_media boolean := tg_table_name = 'messages' and to_jsonb(new) ->> 'message_kind' = 'media';
begin
  if v_member is null then raise exception 'ACTION_MEMBER_REQUIRED'; end if;
  if auth.uid() is not null and v_member <> auth.uid() and not v_is_staff then
    raise exception 'ACTION_OWNER_MISMATCH';
  end if;
  if auth.uid() = v_member and not v_is_staff
     and not v_is_chat_media and not public.is_discoverable(v_member) then
    raise exception 'PROFILE_NOT_READY';
  end if;
  return new;
end;
$$;
revoke execute on function public.require_discoverable_action_member() from public, anon, authenticated;

create function public.my_birthday_sharing() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select p.birthday_sharing_enabled from public.profiles p where p.id = auth.uid()), false);
$$;

create function public.set_my_birthday_sharing(p_enabled boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_enabled is null then raise exception 'INVALID_BIRTHDAY_PREFERENCE'; end if;
  update public.profiles set birthday_sharing_enabled = p_enabled where id = auth.uid();
end;
$$;

create function public.my_birthday_matches()
returns table (match_id uuid, user_id uuid, display_name text)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  return query
    select m.id, p.id, p.display_name
    from public.matches m
    join public.profiles me on me.id = auth.uid() and me.status = 'active'
    join public.profiles p on p.id = case when m.user_a = auth.uid() then m.user_b else m.user_a end
    where m.ended_at is null
      and auth.uid() in (m.user_a, m.user_b)
      and p.status = 'active'
      and p.birthday_sharing_enabled
      and p.birth_date is not null
      and extract(month from p.birth_date) = extract(month from current_date)
      and extract(day from p.birth_date) = extract(day from current_date)
      and not public.blocked_between(m.user_a, m.user_b)
    order by p.display_name;
end;
$$;

create function public.birthday_notifications_tick(p_birthday_on date default current_date) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_delivery record;
  v_count int := 0;
begin
  if p_birthday_on is null then raise exception 'INVALID_BIRTHDAY_DATE'; end if;
  for v_delivery in
    select m.id as match_id, celebrant.id as celebrating_user, recipient.id as recipient_user
    from public.matches m
    join public.profiles celebrant on celebrant.id = m.user_a
    join public.profiles recipient on recipient.id = m.user_b
    where m.ended_at is null and celebrant.status = 'active' and recipient.status = 'active'
      and celebrant.birthday_sharing_enabled and celebrant.birth_date is not null
      and extract(month from celebrant.birth_date) = extract(month from p_birthday_on)
      and extract(day from celebrant.birth_date) = extract(day from p_birthday_on)
      and not public.blocked_between(m.user_a, m.user_b)
    union all
    select m.id, celebrant.id, recipient.id
    from public.matches m
    join public.profiles celebrant on celebrant.id = m.user_b
    join public.profiles recipient on recipient.id = m.user_a
    where m.ended_at is null and celebrant.status = 'active' and recipient.status = 'active'
      and celebrant.birthday_sharing_enabled and celebrant.birth_date is not null
      and extract(month from celebrant.birth_date) = extract(month from p_birthday_on)
      and extract(day from celebrant.birth_date) = extract(day from p_birthday_on)
      and not public.blocked_between(m.user_a, m.user_b)
  loop
    insert into public.birthday_notification_deliveries
      (celebrating_user, recipient_user, match_id, birthday_on)
    values (v_delivery.celebrating_user, v_delivery.recipient_user, v_delivery.match_id, p_birthday_on)
    on conflict do nothing;
    if found then
      perform public.signal_member_event(v_delivery.recipient_user, 'birthday', null, v_delivery.match_id);
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

revoke execute on function public.my_birthday_sharing(), public.set_my_birthday_sharing(boolean),
  public.my_birthday_matches(), public.birthday_notifications_tick(date) from public, anon;
grant execute on function public.my_birthday_sharing(), public.set_my_birthday_sharing(boolean),
  public.my_birthday_matches() to authenticated;
grant execute on function public.birthday_notifications_tick(date) to service_role;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    execute 'create extension if not exists pg_cron';
    execute $q$select cron.schedule('zaya-anniversaires-quotidiens', '0 9 * * *',
      'select public.birthday_notifications_tick(current_date)')$q$;
  end if;
end $$;

create or replace function public.submit_chat_media(p_match uuid, p_storage_path text, p_file_name text, p_mime_type text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_match public.matches;
  v_size bigint;
  v_message uuid;
  v_max_size bigint := least(cfg_int('chat_media_max_size_bytes', 10485760), 10485760);
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('chat_media_enabled', false) then raise exception 'MEDIA_DISABLED'; end if;
  if p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 180
    or p_file_name ~ '[/\\]' then raise exception 'INVALID_MEDIA_NAME'; end if;
  if p_mime_type not in ('image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
      'video/mp4', 'video/quicktime') then raise exception 'INVALID_MEDIA_TYPE'; end if;
  if not (
    (p_mime_type = 'image/jpeg' and p_file_name ~* '\.(jpe?g)$') or
    (p_mime_type = 'image/png' and p_file_name ~* '\.png$') or
    (p_mime_type = 'image/webp' and p_file_name ~* '\.webp$') or
    (p_mime_type = 'image/heic' and p_file_name ~* '\.heic$') or
    (p_mime_type = 'image/heif' and p_file_name ~* '\.heif$') or
    (p_mime_type = 'video/mp4' and p_file_name ~* '\.mp4$') or
    (p_mime_type = 'video/quicktime' and p_file_name ~* '\.mov$')
  ) then raise exception 'MEDIA_EXTENSION_MISMATCH'; end if;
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
  if p_storage_path is null or p_storage_path !~ ('^' || p_match::text || '/' || v_me::text || '/[0-9]+\.[a-z0-9]{1,8}$') then
    raise exception 'INVALID_MEDIA_PATH';
  end if;
  select coalesce((o.metadata->>'size')::bigint, 0) into v_size from storage.objects o
    where o.bucket_id = 'chat-media' and o.name = p_storage_path and o.owner_id = v_me::text
      and o.metadata->>'mimetype' = p_mime_type;
  if not found or v_size < 1 or v_size > v_max_size then raise exception 'INVALID_MEDIA_FILE'; end if;

  insert into public.messages(match_id, sender_id, body, message_kind, media_path, media_mime_type, media_file_name)
    values (p_match, v_me, case when p_mime_type like 'image/%' then 'Photo' else 'Vidéo' end,
      'media', p_storage_path, p_mime_type, btrim(p_file_name))
    returning id into v_message;
  return jsonb_build_object('status', 'sent', 'message_id', v_message);
end;
$$;
revoke execute on function public.submit_chat_media(uuid, text, text, text) from public, anon;
grant execute on function public.submit_chat_media(uuid, text, text, text) to authenticated;

create or replace function public.send_chat_location(p_match uuid, p_latitude double precision, p_longitude double precision)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  raise exception 'LOCATION_DISABLED';
end;
$$;
revoke execute on function public.send_chat_location(uuid, double precision, double precision)
  from public, anon, authenticated;
