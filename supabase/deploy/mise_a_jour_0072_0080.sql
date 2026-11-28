-- ZAYA — MISE À JOUR : migrations 0072 a 0080 (historique des notifications, Fleur, Boutique, medias, moderation, visiteurs Premium).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'messages' and column_name = 'sticker_id') then raise exception 'Il manque la mise a jour 0060 a 0065 : collez-la d''abord.'; end if;
  if to_regclass('public.conversation_hidden') is null then raise exception 'Il manque la mise a jour 0066 a 0071 : collez-la d''abord.'; end if;
end $zaya$;

-- ═════════════════════════════ 0072_historique_notifications.sql
do $zaya$
begin
  if to_regclass('public.member_notifications') is not null then
    raise notice '0072_historique_notifications : déjà présente, ignorée';
  else
    execute $m0072$
-- 0072 : historique des notifications (demande du propriétaire, 26/11/2026).
-- Les signaux instantanés (0055) sont effacés au bout d'un jour : l'historique vit dans sa propre table, alimentée
-- par le serveur à chaque signal utile. Les événements du même type encore non lus sont regroupés (« 3 nouveaux
-- messages ») ; aucun nom ni contenu privé n'est conservé, seulement le type, le nombre et la date.

insert into app_config (key, value, description, is_public) values
  ('notifications_keep_days', '60', 'Durée de conservation de l''historique des notifications (jours)', false),
  ('notifications_group_hours', '12', 'Regrouper les notifications non lues du même type pendant ce nombre d''heures', false)
on conflict (key) do nothing;

create table public.member_notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('like', 'match', 'message', 'visit', 'premium')),
  count int not null default 1 check (count > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  read_at timestamptz
);
create index member_notifications_user_idx on public.member_notifications (user_id, updated_at desc);
alter table public.member_notifications enable row level security;
create policy member_notifications_own on public.member_notifications for select to authenticated
  using (user_id = auth.uid());
revoke all on public.member_notifications from anon, authenticated;
grant select on public.member_notifications to authenticated;

-- Chaque signal utile alimente l'historique (regroupement des non-lus récents du même type ; ménage des anciens).
create function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium')
     or not exists (select 1 from profiles where id = new.user_id) then
    return null;
  end if;
  update member_notifications set count = count + 1, updated_at = now()
  where id = (select id from member_notifications
              where user_id = new.user_id and kind = new.kind and read_at is null
                and updated_at > now() - make_interval(hours => cfg_int('notifications_group_hours', 12))
              order by updated_at desc limit 1);
  if not found then
    insert into member_notifications (user_id, kind) values (new.user_id, new.kind);
  end if;
  delete from member_notifications
  where user_id = new.user_id and updated_at < now() - make_interval(days => cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;

create trigger member_signals_history after insert on public.member_signals
  for each row execute function public.notification_from_signal();

-- Historique du membre connecté, du plus récent au plus ancien.
create function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id, 'kind', n.kind, 'count', n.count, 'at', n.updated_at, 'read', n.read_at is not null)
         order by n.updated_at desc), '[]'::jsonb)
  from (select * from member_notifications where user_id = auth.uid()
        order by updated_at desc limit greatest(1, least(coalesce(p_limit, 50), 200))) n;
$$;

create function public.unread_notifications_count() returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(count), 0)::int from member_notifications where user_id = auth.uid() and read_at is null;
$$;

-- Ouverture de l'écran : tout est marqué comme lu.
create function public.mark_notifications_read() returns int
language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  update member_notifications set read_at = now() where user_id = auth.uid() and read_at is null;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notifications_read() from public, anon;
grant execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notifications_read() to authenticated;
$m0072$;
    raise notice '0072_historique_notifications : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0073_fleur_compliment.sql
do $zaya$
begin
  if to_regprocedure('public.send_flower(uuid,text)') is not null then
    raise notice '0073_fleur_compliment : déjà présente, ignorée';
  else
    execute $m0073$
-- Compliment personnalisé avec une Fleur Premium (demande du propriétaire, 28/11/2026).
-- Le texte est filtré côté serveur avant tout like et n'est jamais conservé lorsqu'il est refusé.

alter table public.interests add column flower_note text;
alter table public.interests add constraint interests_flower_note_check check (
  flower_note is null or (is_flower and char_length(btrim(flower_note)) between 1 and 160)
);
insert into public.app_config (key, value, description, is_public) values
  ('flower_compliments_enabled', 'true', 'Autoriser un compliment personnel avec une Fleur Premium', true)
on conflict (key) do nothing;

alter table public.message_violations drop constraint message_violations_context_check;
alter table public.message_violations add constraint message_violations_context_check
  check (context in ('message', 'post', 'comment', 'flower'));

drop function public.send_flower(uuid);
create function public.send_flower(p_target uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_note text := btrim(coalesce(p_note, ''));
  v_result jsonb;
  v_category text;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('flowers_enabled', false) then raise exception 'FEATURE_DISABLED'; end if;
  if not is_premium(v_me) then raise exception 'PREMIUM_REQUIRED'; end if;
  if v_me = p_target then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from profiles where id = v_me and status = 'active' and account_type = 'candidate') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not is_discoverable(p_target) or blocked_between(v_me, p_target) then raise exception 'TARGET_UNAVAILABLE'; end if;
  if char_length(v_note) not between 1 and 160 then raise exception 'INVALID_FLOWER_NOTE'; end if;
  if exists (select 1 from interests where from_user = v_me and to_user = p_target and is_flower) then
    return jsonb_build_object('status', 'already_sent');
  end if;

  -- Les tentatives refusées comptent aussi dans le plafond pour limiter les essais de contournement.
  if (
    select count(*) from interests
    where from_user = v_me and is_flower and flower_at >= date_trunc('day', now())
  ) + (
    select count(*) from message_violations
    where user_id = v_me and context = 'flower' and created_at >= date_trunc('day', now())
  ) >= cfg_int('flowers_per_day', 3) then
    raise exception 'FLOWER_LIMIT';
  end if;

  v_category := message_violation_category(v_note);
  if v_category is null and contains_link(v_note) then v_category := 'link'; end if;
  if v_category is null and contains_contact_details(v_note) then v_category := 'contact_details'; end if;
  if v_category is null and scam_category(v_note) is not null then v_category := 'money_request'; end if;
  if v_category is not null then
    insert into message_violations (user_id, category, context) values (v_me, v_category, 'flower');
    return jsonb_build_object('status', 'blocked', 'category', v_category);
  end if;

  -- Le like, le quota, l'éligibilité et le match restent décidés par la fonction serveur existante.
  v_result := send_like(p_target);
  if v_result ->> 'status' not in ('liked', 'matched', 'already_liked') then return v_result; end if;

  update interests
  set is_flower = true, flower_at = now(), flower_note = v_note
  where from_user = v_me and to_user = p_target;
  return v_result || jsonb_build_object('flower', true);
end;
$$;
revoke execute on function public.send_flower(uuid, text) from public, anon;
grant execute on function public.send_flower(uuid, text) to authenticated;

drop function public.received_flowers();
create function public.received_flowers()
returns table (interest_id uuid, user_id uuid, display_name text, age int, city text, photo_path text,
               sent_at timestamptz, flower_note text)
language sql stable security definer set search_path = public as $$
  select i.id, p.id, p.display_name, age_of(p.birth_date), ci.name,
         (select ph.storage_path from profile_photos ph
           where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
           order by ph.position limit 1),
         i.flower_at, i.flower_note
  from interests i
  join profiles p on p.id = i.from_user
  left join cities ci on ci.id = p.city_id
  where i.to_user = auth.uid() and i.is_flower and i.status in ('pending', 'accepted')
    and p.status = 'active'
    and (i.status = 'accepted' or is_discoverable(p.id))
    and not blocked_between(i.from_user, i.to_user)
  order by i.flower_at desc;
$$;
revoke execute on function public.received_flowers() from public, anon;
grant execute on function public.received_flowers() to authenticated;
$m0073$;
    raise notice '0073_fleur_compliment : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0074_boutique_cadeaux_sans_compliments.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'shop_compliments_enabled') then
    raise notice '0074_boutique_cadeaux_sans_compliments : déjà présente, ignorée';
  else
    execute $m0074$
-- Retirer les compliments du catalogue de la Boutique à la demande du propriétaire.
-- Les envois et débits déjà réalisés restent dans l'historique financier ; aucune ligne n'est effacée.
insert into public.app_config (key, value, description, is_public) values
  ('shop_compliments_enabled', 'false', 'Afficher et autoriser les compliments de la Boutique', true)
on conflict (key) do update set value = 'false', description = excluded.description, is_public = true;

create or replace function public.shop_catalog() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'enabled', cfg_bool('shop_enabled', false),
    'coins', coalesce((select sum(amount) from wallet_transactions
                       where user_id = auth.uid() and category = 'coins'), 0),
    'payments_open', cfg_bool('payments_enabled', false),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'code', i.code, 'kind', i.kind, 'name_fr', i.name_fr, 'name_en', i.name_en, 'emoji', i.emoji,
        'image_path', i.image_path, 'message_fr', i.message_fr, 'message_en', i.message_en,
        'price_coins', i.price_coins, 'rarity', i.rarity) order by i.position, i.name_fr)
      from shop_items i where i.active and (i.kind <> 'compliment' or cfg_bool('shop_compliments_enabled', false))),
      '[]'::jsonb))
  where auth.uid() is not null;
$$;

create or replace function public.send_shop_item(p_item uuid, p_to uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_item shop_items;
  v_balance int;
  v_send uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('shop_enabled', false) then raise exception 'FEATURE_DISABLED'; end if;
  select * into v_item from shop_items where id = p_item and active;
  if not found or (v_item.kind = 'compliment' and not cfg_bool('shop_compliments_enabled', false)) then
    raise exception 'ITEM_NOT_FOUND';
  end if;
  if v_item.price_coins is null then raise exception 'PRICE_NOT_SET'; end if;
  if p_to is null or p_to = v_me then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from profiles where id = p_to and status = 'active') or blocked_between(v_me, p_to) then
    raise exception 'TARGET_UNAVAILABLE';
  end if;
  if (select count(*) from shop_sends where from_user = v_me and created_at >= now() - interval '24 hours')
     >= cfg_int('shop_sends_per_day', 20) then
    raise exception 'DAILY_LIMIT';
  end if;

  perform pg_advisory_xact_lock(hashtext('wallet:' || v_me::text));
  select coalesce(sum(amount), 0) into v_balance from wallet_transactions where user_id = v_me and category = 'coins';
  if v_balance < v_item.price_coins then raise exception 'INSUFFICIENT_COINS'; end if;

  insert into shop_sends (item_id, from_user, to_user, price_coins)
    values (v_item.id, v_me, p_to, v_item.price_coins) returning id into v_send;
  insert into wallet_transactions (user_id, category, asset, amount, reason, ref)
    values (v_me, 'coins', 'coins', -v_item.price_coins,
            'Cadeau envoyé : ' || v_item.name_fr, 'shop:' || v_send);
  return jsonb_build_object('status', 'sent', 'send_id', v_send, 'coins', v_balance - v_item.price_coins);
end;
$$;
$m0074$;
    raise notice '0074_boutique_cadeaux_sans_compliments : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0075_pieces_jointes_messagerie.sql
do $zaya$
begin
  if to_regclass('public.chat_media_submissions') is not null then
    raise notice '0075_pieces_jointes_messagerie : déjà présente, ignorée';
  else
    execute $m0075$
-- Pièces jointes privées pour les matchs : stockage privé, limites serveur et examen humain avant livraison.
insert into public.app_config (key, value, description, is_public) values
  ('chat_media_enabled', 'true', 'Autoriser le dépôt de pièces jointes dans les conversations', true),
  ('chat_media_max_size_bytes', '10485760', 'Taille maximale d’une pièce jointe de messagerie (octets)', true),
  ('chat_media_review_required', 'true', 'Exiger la validation d’un modérateur avant livraison des pièces jointes', true)
on conflict (key) do nothing;

alter table public.messages
  add column media_mime_type text,
  add column media_file_name text;

alter table public.messages drop constraint messages_kind_check;
alter table public.messages add constraint messages_kind_check
  check (message_kind in ('text', 'voice', 'sticker', 'media'));
alter table public.messages drop constraint messages_media_payload_check;
alter table public.messages add constraint messages_media_payload_check check (
  (message_kind = 'text' and media_path is null and media_duration_seconds is null
    and sticker_id is null and media_mime_type is null and media_file_name is null)
  or (message_kind = 'voice' and media_path is not null and media_duration_seconds between 1 and 60
    and sticker_id is null and media_mime_type is null and media_file_name is null)
  or (message_kind = 'sticker' and media_path is null and media_duration_seconds is null
    and sticker_id in ('heart_bounce', 'laugh_shake', 'kiss_pulse', 'hug_squeeze',
      'party_spin', 'prayer_bounce', 'rose_sway', 'fire_flicker')
    and media_mime_type is null and media_file_name is null)
  or (message_kind = 'media' and media_path is not null and media_duration_seconds is null
    and sticker_id is null and media_mime_type is not null and media_file_name is not null
    and char_length(media_file_name) between 1 and 180)
);

create table public.chat_media_submissions (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  storage_path text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 180),
  mime_type text not null,
  size_bytes bigint not null check (size_bytes > 0),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  submitted_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references public.profiles(id),
  decision_reason text,
  message_id uuid references public.messages(id),
  check ((status = 'pending' and decided_at is null and decided_by is null and message_id is null)
      or (status <> 'pending' and decided_at is not null and decided_by is not null)),
  check (decision_reason is null or char_length(decision_reason) <= 500)
);
create index chat_media_review_queue_idx on public.chat_media_submissions(submitted_at)
  where status = 'pending';

create table public.chat_media_reviews (
  id bigint generated always as identity primary key,
  submission_id uuid not null references public.chat_media_submissions(id),
  moderator_id uuid not null references public.profiles(id),
  decision text not null check (decision in ('approved', 'rejected')),
  reason text,
  created_at timestamptz not null default now()
);

alter table public.chat_media_submissions enable row level security;
alter table public.chat_media_reviews enable row level security;
create policy chat_media_submissions_read_owner_staff on public.chat_media_submissions
  for select to authenticated using (
    sender_id = auth.uid() or auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[])
  );
create policy chat_media_reviews_read_staff on public.chat_media_reviews
  for select to authenticated using (auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[]));
revoke all on public.chat_media_submissions, public.chat_media_reviews from anon, authenticated;
grant select on public.chat_media_submissions, public.chat_media_reviews to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat-media', 'chat-media', false, 10485760, array[
  'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
  'video/mp4', 'video/quicktime', 'application/pdf', 'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'text/plain'
])
on conflict (id) do update set public = false, file_size_limit = 10485760, allowed_mime_types = excluded.allowed_mime_types;

create function public.can_upload_chat_media() returns boolean
language sql stable security definer set search_path = public as $$
  select (select count(*) from storage.objects o
          where o.bucket_id = 'chat-media' and o.owner_id = auth.uid()::text
            and o.created_at > now() - interval '1 minute') < cfg_int('message_rate_per_minute', 20);
$$;
revoke execute on function public.can_upload_chat_media() from public, anon;
grant execute on function public.can_upload_chat_media() to authenticated;

create policy chat_media_upload_match_member on storage.objects
  for insert to authenticated with check (
    bucket_id = 'chat-media' and cardinality(storage.foldername(name)) = 2
    and (storage.foldername(name))[2] = auth.uid()::text
    and exists (
      select 1 from public.matches m where m.id::text = (storage.foldername(name))[1]
        and auth.uid() in (m.user_a, m.user_b) and m.ended_at is null
        and not public.blocked_between(m.user_a, m.user_b)
    )
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.status = 'active')
    and public.cfg_bool('chat_media_enabled', false)
    and public.can_upload_chat_media()
  );

create policy chat_media_read_submission_or_message on storage.objects
  for select to authenticated using (
    bucket_id = 'chat-media' and (
      exists (select 1 from public.chat_media_submissions s
        where s.storage_path = storage.objects.name and s.status = 'pending'
          and (s.sender_id = auth.uid()
            or public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[])))
      or exists (select 1 from public.messages msg join public.matches m on m.id = msg.match_id
        where msg.media_path = storage.objects.name and msg.message_kind = 'media' and msg.unsent_at is null
          and auth.uid() in (m.user_a, m.user_b) and not public.blocked_between(m.user_a, m.user_b)
          and not exists (select 1 from public.message_hidden h where h.message_id = msg.id and h.user_id = auth.uid()))
      )
    )
  );
create policy chat_media_delete_owner on storage.objects
  for delete to authenticated using (bucket_id = 'chat-media' and (storage.foldername(name))[2] = auth.uid()::text);

create function public.submit_chat_media(p_match uuid, p_storage_path text, p_file_name text, p_mime_type text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_match public.matches;
  v_size bigint;
  v_submission uuid;
  v_max_size bigint := least(cfg_int('chat_media_max_size_bytes', 10485760), 10485760);
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('chat_media_enabled', false) then raise exception 'MEDIA_DISABLED'; end if;
  if not cfg_bool('chat_media_review_required', true) then raise exception 'MEDIA_REVIEW_REQUIRED'; end if;
  if p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 180
    or p_file_name ~ '[/\\]' then raise exception 'INVALID_MEDIA_NAME'; end if;
  if p_mime_type not in (
    'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
    'video/mp4', 'video/quicktime', 'application/pdf', 'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'text/plain'
  ) then raise exception 'INVALID_MEDIA_TYPE'; end if;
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
  if (select count(*) from public.messages where sender_id = v_me and created_at > now() - interval '1 minute')
       + (select count(*) from public.chat_media_submissions where sender_id = v_me and submitted_at > now() - interval '1 minute')
     >= cfg_int('message_rate_per_minute', 20) then raise exception 'MESSAGE_RATE_LIMITED'; end if;
  if p_storage_path is null or p_storage_path !~ ('^' || p_match::text || '/' || v_me::text || '/[0-9]+\.[a-z0-9]{1,8}$') then
    raise exception 'INVALID_MEDIA_PATH';
  end if;
  select coalesce((o.metadata->>'size')::bigint, 0) into v_size from storage.objects o
    where o.bucket_id = 'chat-media' and o.name = p_storage_path and o.owner_id = v_me::text
      and o.metadata->>'mimetype' = p_mime_type;
  if not found or v_size < 1 or v_size > v_max_size then raise exception 'INVALID_MEDIA_FILE'; end if;

  insert into public.chat_media_submissions(match_id, sender_id, storage_path, file_name, mime_type, size_bytes)
    values (p_match, v_me, p_storage_path, btrim(p_file_name), p_mime_type, v_size)
    returning id into v_submission;
  return jsonb_build_object('status', 'pending_review', 'submission_id', v_submission);
end;
$$;
revoke execute on function public.submit_chat_media(uuid, text, text, text) from public, anon;
grant execute on function public.submit_chat_media(uuid, text, text, text) to authenticated;

create function public.admin_chat_media_queue()
returns table (submission_id uuid, match_id uuid, sender_id uuid, file_name text, mime_type text,
               size_bytes bigint, storage_path text, submitted_at timestamptz)
language sql stable security definer set search_path = public as $$
  select s.id, s.match_id, s.sender_id, s.file_name, s.mime_type, s.size_bytes, s.storage_path, s.submitted_at
  from public.chat_media_submissions s
  where s.status = 'pending'
    and auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[])
  order by s.submitted_at;
$$;

create function public.admin_decide_chat_media(p_submission uuid, p_decision text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_row public.chat_media_submissions;
  v_message uuid;
begin
  if not auth_is_staff(array['super_admin', 'admin', 'moderator']::staff_role[]) then raise exception 'FORBIDDEN'; end if;
  if p_decision not in ('approved', 'rejected') then raise exception 'INVALID_DECISION'; end if;
  if p_decision = 'rejected' and coalesce(btrim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  select * into v_row from public.chat_media_submissions where id = p_submission for update;
  if not found or v_row.status <> 'pending' then raise exception 'SUBMISSION_NOT_PENDING'; end if;
  if p_decision = 'approved' then
    if not exists (select 1 from public.matches m where m.id = v_row.match_id and m.ended_at is null
      and not blocked_between(m.user_a, m.user_b)) then raise exception 'MATCH_ENDED'; end if;
    insert into public.messages(match_id, sender_id, body, message_kind, media_path, media_mime_type, media_file_name)
      values (v_row.match_id, v_row.sender_id,
        case when v_row.mime_type like 'image/%' then 'Photo'
             when v_row.mime_type like 'video/%' then 'Vidéo'
             else 'Fichier : ' || v_row.file_name end,
        'media', v_row.storage_path, v_row.mime_type, v_row.file_name)
      returning id into v_message;
  end if;
  update public.chat_media_submissions set status = p_decision, decided_at = now(), decided_by = auth.uid(),
      decision_reason = nullif(btrim(p_reason), ''), message_id = v_message
    where id = p_submission;
  insert into public.chat_media_reviews(submission_id, moderator_id, decision, reason)
    values (p_submission, auth.uid(), p_decision, nullif(btrim(p_reason), ''));
  perform write_audit('chat_media.' || p_decision, 'chat_media_submissions', p_submission::text,
    jsonb_build_object('status', v_row.status), jsonb_build_object('status', p_decision), p_reason);
  return jsonb_build_object('status', p_decision, 'message_id', v_message);
end;
$$;
revoke execute on function public.admin_chat_media_queue() from public, anon;
revoke execute on function public.admin_decide_chat_media(uuid, text, text) from public, anon;
grant execute on function public.admin_chat_media_queue() to authenticated;
grant execute on function public.admin_decide_chat_media(uuid, text, text) to authenticated;
$m0075$;
    raise notice '0075_pieces_jointes_messagerie : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0076_suppression_boutique_cadeaux.sql
do $zaya$
begin
  if position('FEATURE_DISABLED' in pg_get_functiondef('public.send_shop_item(uuid,uuid)'::regprocedure)) > 0 then
    raise notice '0076_suppression_boutique_cadeaux : déjà présente, ignorée';
  else
    execute $m0076$
-- Retrait complet de la Boutique de cadeaux sur demande du propriétaire (28/11/2026).
-- Les achats, envois et débits passés restent lisibles : l'historique financier est append-only.
-- La Fleur Premium de la migration 0073 reste un compliment distinct, hors Boutique.

insert into public.app_config (key, value, description, is_public) values
  ('shop_enabled', 'false', 'Boutique de cadeaux désactivée à la demande du propriétaire', true),
  ('shop_compliments_enabled', 'false', 'Compliments de Boutique désactivés', true)
on conflict (key) do update
set value = excluded.value, description = excluded.description, is_public = excluded.is_public;

update public.shop_items
set active = false, updated_at = now()
where active;

create or replace function public.shop_catalog() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'enabled', false,
    'coins', coalesce((select sum(amount) from wallet_transactions
                       where user_id = auth.uid() and category = 'coins'), 0),
    'payments_open', false,
    'items', '[]'::jsonb)
  where auth.uid() is not null;
$$;

create or replace function public.send_shop_item(p_item uuid, p_to uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  raise exception 'FEATURE_DISABLED';
end;
$$;

create or replace function public.admin_save_shop_item(p_id uuid, p_item jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if not auth_is_staff(array['super_admin', 'admin', 'finance']::staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  raise exception 'FEATURE_DISABLED';
  return null;
end;
$$;
$m0076$;
    raise notice '0076_suppression_boutique_cadeaux : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0077_messagerie_position_et_medias.sql
do $zaya$
begin
  if to_regprocedure('public.send_chat_location(uuid,double precision,double precision)') is not null then
    raise notice '0077_messagerie_position_et_medias : déjà présente, ignorée';
  else
    execute $m0077$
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
$m0077$;
    raise notice '0077_messagerie_position_et_medias : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0078_indicateur_saisie.sql
do $zaya$
begin
  if exists (select 1 from pg_policy where polname = 'chat_typing_members_read') then
    raise notice '0078_indicateur_saisie : déjà présente, ignorée';
  else
    execute $m0078$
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
$m0078$;
    raise notice '0078_indicateur_saisie : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0079_moderation_messages_trois_infractions.sql
do $zaya$
begin
  if to_regclass('public.message_violation_streaks') is not null then
    raise notice '0079_moderation_messages_trois_infractions : déjà présente, ignorée';
  else
    execute $m0079$
-- Modération serveur : vocabulaire bloquant administrable et bannissement après 3 tentatives bloquées consécutives.
-- Les textes refusés ne sont jamais enregistrés ; seule la catégorie de violation est conservée.
insert into public.app_config (key, value, description, is_public) values
  ('message_violation_ban_after', '3', 'Tentatives de message bloquées consécutives avant bannissement', false)
on conflict (key) do nothing;

insert into public.moderation_terms (term, category, severity, lang) values
  ('penis', 'sexual_content', 3, 'fr'),
  ('pénis', 'sexual_content', 3, 'fr'),
  ('vagin', 'sexual_content', 3, 'fr'),
  ('vulve', 'sexual_content', 3, 'fr'),
  ('masturbation', 'sexual_content', 3, 'fr'),
  ('masturber', 'sexual_content', 3, 'fr'),
  ('fellation', 'sexual_content', 3, 'fr'),
  ('sperme', 'sexual_content', 3, 'fr'),
  ('éjaculation', 'sexual_content', 3, 'fr'),
  ('ejaculation', 'sexual_content', 3, 'fr'),
  ('pornographie', 'sexual_content', 3, 'fr'),
  ('porno', 'sexual_content', 3, 'fr'),
  ('bite', 'sexual_content', 3, 'fr'),
  ('sexe', 'sexual_content', 3, 'fr'),
  ('baiser', 'sexual_content', 3, 'fr'),
  ('baise', 'sexual_content', 3, 'fr'),
  ('enculer', 'sexual_content', 3, 'fr'),
  ('enculé', 'sexual_content', 3, 'fr'),
  ('sucer', 'sexual_content', 3, 'fr'),
  ('suce-moi', 'sexual_content', 3, 'fr'),
  ('pute', 'harassment', 3, 'fr'),
  ('salope', 'harassment', 3, 'fr'),
  ('connard', 'harassment', 3, 'fr'),
  ('connasse', 'harassment', 3, 'fr'),
  ('nique ta mère', 'harassment', 3, 'fr'),
  ('fils de pute', 'harassment', 3, 'fr'),
  ('je vais te frapper', 'threat', 3, 'fr'),
  ('je vais te retrouver', 'threat', 3, 'fr'),
  ('you are a slut', 'harassment', 3, 'en'),
  ('you are a whore', 'harassment', 3, 'en'),
  ('fuck you', 'harassment', 3, 'en'),
  ('i will hurt you', 'threat', 3, 'en'),
  ('i will kill you', 'threat', 3, 'en'),
  ('penis', 'sexual_content', 3, 'en'),
  ('vagina', 'sexual_content', 3, 'en'),
  ('masturbation', 'sexual_content', 3, 'en'),
  ('pornography', 'sexual_content', 3, 'en')
on conflict (term, lang) do nothing;

create table public.message_violation_streaks (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  consecutive_count integer not null default 0 check (consecutive_count >= 0),
  last_violation_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.message_violation_streaks enable row level security;
revoke all on public.message_violation_streaks from anon, authenticated;

-- `created_by IS NULL` désigne une sanction automatique émise par le serveur, jamais une action d'un membre.
alter table public.sanctions alter column created_by drop not null;
comment on column public.sanctions.created_by is 'Agent à l''origine de la sanction ; NULL = action automatique du serveur.';

create function public.apply_message_violation_streak() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_streak integer;
  v_threshold integer := greatest(cfg_int('message_violation_ban_after', 3), 1);
begin
  insert into public.message_violation_streaks(user_id, consecutive_count, last_violation_at, updated_at)
  values (new.user_id, 1, now(), now())
  on conflict (user_id) do update
    set consecutive_count = public.message_violation_streaks.consecutive_count + 1,
        last_violation_at = now(), updated_at = now()
  returning consecutive_count into v_streak;

  if v_streak >= v_threshold and not exists (
    select 1 from public.sanctions s
    where s.user_id = new.user_id and s.kind = 'ban' and s.appeal_status <> 'overturned'
  ) then
    insert into public.sanctions(user_id, kind, reason, starts_at, ends_at, created_by)
    values (new.user_id, 'ban', 'Trois violations consécutives du filtre de modération', now(), null, null);
    update public.profiles set status = 'banned' where id = new.user_id and status = 'active';
  end if;
  return new;
end;
$$;
revoke all on function public.apply_message_violation_streak() from public, anon, authenticated;

create trigger message_violation_streak_after_insert
  after insert on public.message_violations
  for each row execute function public.apply_message_violation_streak();

create function public.reset_message_violation_streak_after_send() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.message_violation_streaks(user_id, consecutive_count, last_violation_at, updated_at)
  values (new.sender_id, 0, null, now())
  on conflict (user_id) do update
    set consecutive_count = 0, last_violation_at = null, updated_at = now();
  return new;
end;
$$;
revoke all on function public.reset_message_violation_streak_after_send() from public, anon, authenticated;

create trigger message_violation_streak_reset_after_send
  after insert on public.messages
  for each row when (new.unsent_at is null)
  execute function public.reset_message_violation_streak_after_send();
$m0079$;
    raise notice '0079_moderation_messages_trois_infractions : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0080_notifications_sources_visiteurs_premium.sql
do $zaya$
begin
  if to_regprocedure('public.my_profile_visitors(integer)') is not null then
    raise notice '0080_notifications_sources_visiteurs_premium : déjà présente, ignorée';
  else
    execute $m0080$
-- Notifications contextualisées et liste des visiteurs réservée à Premium.
-- Les événements de messagerie ne contiennent jamais le texte du message.

alter table public.member_signals add column if not exists actor_id uuid references public.profiles(id) on delete set null;
alter table public.member_notifications add column if not exists actor_id uuid references public.profiles(id) on delete set null;
alter table public.member_notifications add column if not exists entity_id uuid;

create or replace function public.signal_member_event(p_user uuid, p_kind text, p_actor uuid, p_entity uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_user is null then return; end if;
  delete from member_signals where user_id = p_user and created_at < now() - interval '1 day';
  insert into member_signals (user_id, kind, actor_id, entity_id)
    values (p_user, p_kind, p_actor, p_entity);
end;
$$;
revoke execute on function public.signal_member_event(uuid, text, uuid, uuid) from public, anon, authenticated;

create or replace function public.signals_after_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  case tg_table_name
    when 'interests' then
      -- Les likes restent anonymes dans l'historique des notifications.
      perform signal_member_event(new.to_user, 'like', null, null);
    when 'matches' then
      perform signal_member_event(new.user_a, 'match', new.user_b, new.id);
      perform signal_member_event(new.user_b, 'match', new.user_a, new.id);
    when 'messages' then
      perform signal_member_event(
        (select case when m.user_a = new.sender_id then m.user_b else m.user_a end from matches m where m.id = new.match_id),
        'message', new.sender_id, new.match_id);
    when 'profile_photos' then
      perform signal_member(coalesce(new.user_id, old.user_id), 'photo');
    when 'premium_grants' then
      perform signal_member(new.user_id, 'premium');
    when 'profiles' then
      perform signal_member(new.id, 'profile');
    when 'profile_views' then
      perform signal_member_event(new.viewed, 'visit', new.viewer, null);
  end case;
  return null;
end;
$$;
revoke execute on function public.signals_after_change() from public, anon, authenticated;

create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium')
     or not exists (select 1 from profiles where id = new.user_id) then
    return null;
  end if;
  update member_notifications set count = count + 1, updated_at = now()
  where id = (
    select n.id from member_notifications n
    where n.user_id = new.user_id and n.kind = new.kind and n.read_at is null
      and n.actor_id is not distinct from new.actor_id
      and n.entity_id is not distinct from new.entity_id
      and n.updated_at > now() - make_interval(hours => cfg_int('notifications_group_hours', 12))
    order by n.updated_at desc limit 1
  );
  if not found then
    insert into member_notifications (user_id, kind, actor_id, entity_id)
      values (new.user_id, new.kind, new.actor_id, new.entity_id);
  end if;
  delete from member_notifications
  where user_id = new.user_id and updated_at < now() - make_interval(days => cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;

-- Les identités sont renvoyées seulement quand la relation autorise déjà à les voir : match actif pour un message,
-- et Premium + choix de discrétion respecté pour les visites. Les likes restent sans nom.
create or replace function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id, 'kind', n.kind, 'count', n.count, 'at', n.updated_at, 'read', n.read_at is not null,
           'entity_id', n.entity_id,
           'source_name', case
             when n.kind in ('message', 'match') and exists (
               select 1 from matches m
               where m.id = n.entity_id and m.ended_at is null
                 and auth.uid() in (m.user_a, m.user_b)
                 and n.actor_id in (m.user_a, m.user_b)
                 and not blocked_between(m.user_a, m.user_b)
             ) then (select p.display_name from profiles p where p.id = n.actor_id and p.status = 'active')
             else null end)
         order by n.updated_at desc), '[]'::jsonb)
  from (select * from member_notifications where user_id = auth.uid()
        order by updated_at desc limit greatest(1, least(coalesce(p_limit, 50), 200))) n;
$$;

revoke all on public.member_notifications from anon, authenticated;
grant select on public.member_notifications to authenticated;

create function public.my_profile_visitors(p_limit int default 50)
returns table (id uuid, display_name text, age int, city text, is_verified boolean, is_premium boolean,
               photo_path text, viewed_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_premium(auth.uid()) then raise exception 'PREMIUM_REQUIRED'; end if;
  return query
    select p.id, p.display_name, age_of(p.birth_date), c.name,
           p.verification_status = 'verified', public.is_premium(p.id),
           (select ph.storage_path from profile_photos ph
             where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
             order by ph.position limit 1), latest.viewed_at
    from (
      select distinct on (v.viewer) v.viewer, v.viewed_at
      from profile_views v
      join profiles visitor on visitor.id = v.viewer
      where v.viewed = auth.uid() and not v.discreet and not visitor.discreet_browsing
        and v.viewed_at >= now() - interval '30 days'
        and is_discoverable(v.viewer) and not blocked_between(v.viewer, auth.uid())
      order by v.viewer, v.viewed_at desc
    ) latest
    join profiles p on p.id = latest.viewer
    left join cities c on c.id = p.city_id
    order by latest.viewed_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;
revoke execute on function public.my_profile_visitors(int) from public, anon;
grant execute on function public.my_profile_visitors(int) to authenticated;
$m0080$;
    raise notice '0080_notifications_sources_visiteurs_premium : appliquée';
  end if;
end $zaya$;

commit;
