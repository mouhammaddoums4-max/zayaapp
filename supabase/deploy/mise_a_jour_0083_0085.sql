-- ZAYA — MISE À JOUR : migrations 0083 a 0085 (notifications systeme, Explorer Pour toi, derniere connexion des matchs).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.member_notifications') is null then raise exception 'La mise a jour 0072 doit d''''abord etre appliquee.'; end if;
  if to_regprocedure('public.my_explore_history(integer)') is null then raise exception 'La migration 0081 doit d''''abord etre appliquee.'; end if;
  if to_regprocedure('public.send_flower(uuid,text)') is null then raise exception 'La migration 0073 doit d''''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0083_notifications_admin.sql
do $zaya$
begin
  if to_regclass('public.system_notifications') is not null then
    raise notice '0083_notifications_admin : déjà présente, ignorée';
  else
    execute $m0083$
-- Notifications système publiées par l'administration : annonces, promotions, publicité et événements.
-- Les campagnes sont générales, sans ciblage à partir des profils sensibles ou des conversations.

create table public.system_notifications (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('promotion', 'advertisement', 'announcement', 'maintenance', 'event')),
  title text not null check (char_length(btrim(title)) between 3 and 100),
  body text not null check (char_length(btrim(body)) between 1 and 1200),
  target_url text check (target_url is null or (char_length(target_url) <= 2048 and target_url ~ '^(https://|zaya://)[^[:space:]]+$')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  status text not null default 'published' check (status in ('published', 'archived')),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  check (ends_at is null or ends_at > starts_at)
);
create index system_notifications_live_idx on public.system_notifications (starts_at desc)
  where status = 'published';
alter table public.system_notifications enable row level security;
revoke all on public.system_notifications from public, anon, authenticated;

create table public.system_notification_reads (
  notification_id uuid not null references public.system_notifications(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key (notification_id, user_id)
);
alter table public.system_notification_reads enable row level security;
revoke all on public.system_notification_reads from public, anon, authenticated;

create function public.can_manage_system_notifications() returns boolean
language sql stable security definer set search_path = public as $$
  select public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]);
$$;
revoke execute on function public.can_manage_system_notifications() from public, anon;
grant execute on function public.can_manage_system_notifications() to authenticated;

create function public.admin_publish_system_notification(
  p_kind text, p_title text, p_body text, p_target_url text default null,
  p_starts_at timestamptz default now(), p_ends_at timestamptz default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_id uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  if p_kind not in ('promotion', 'advertisement', 'announcement', 'maintenance', 'event')
     or p_title is null or char_length(btrim(p_title)) not between 3 and 100
     or p_body is null or char_length(btrim(p_body)) not between 1 and 1200
     or (p_target_url is not null and (char_length(p_target_url) > 2048
         or p_target_url !~ '^(https://|zaya://)[^[:space:]]+$'))
     or p_starts_at is null or (p_ends_at is not null and p_ends_at <= p_starts_at) then
    raise exception 'INVALID_SYSTEM_NOTIFICATION';
  end if;

  insert into public.system_notifications(kind, title, body, target_url, starts_at, ends_at, created_by)
    values (p_kind, btrim(p_title), btrim(p_body), nullif(btrim(p_target_url), ''), p_starts_at, p_ends_at, v_me)
    returning id into v_id;
  perform public.write_audit('system_notification.publish', 'system_notifications', v_id::text, null,
    jsonb_build_object('kind', p_kind, 'title', btrim(p_title), 'starts_at', p_starts_at, 'ends_at', p_ends_at), null);
  return v_id;
end;
$$;
revoke execute on function public.admin_publish_system_notification(text, text, text, text, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.admin_publish_system_notification(text, text, text, text, timestamptz, timestamptz)
  to authenticated;

create function public.admin_archive_system_notification(p_notification uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_old jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  select to_jsonb(s) into v_old from public.system_notifications s where s.id = p_notification for update;
  if v_old is null then return false; end if;
  update public.system_notifications set status = 'archived' where id = p_notification and status = 'published';
  if not found then return false; end if;
  perform public.write_audit('system_notification.archive', 'system_notifications', p_notification::text,
    v_old, jsonb_build_object('status', 'archived'), null);
  return true;
end;
$$;
revoke execute on function public.admin_archive_system_notification(uuid) from public, anon;
grant execute on function public.admin_archive_system_notification(uuid) to authenticated;

create or replace function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security definer set search_path = public as $$
  with rows as (
    select n.updated_at as sort_at,
      jsonb_build_object('id', n.id, 'kind', n.kind, 'count', n.count, 'at', n.updated_at,
        'read', n.read_at is not null, 'entity_id', n.entity_id, 'system', false,
        'source_name', case
          when n.kind in ('message', 'match') and exists (
            select 1 from matches m where m.id = n.entity_id and m.ended_at is null
              and auth.uid() in (m.user_a, m.user_b) and n.actor_id in (m.user_a, m.user_b)
              and not blocked_between(m.user_a, m.user_b)
          ) then (select p.display_name from profiles p where p.id = n.actor_id and p.status = 'active')
          else null end) as item
    from public.member_notifications n where n.user_id = auth.uid()
    union all
    select s.starts_at as sort_at,
      jsonb_build_object('id', s.id, 'kind', s.kind, 'count', 1, 'at', s.starts_at,
        'read', r.notification_id is not null, 'system', true, 'title', s.title, 'body', s.body,
        'target_url', s.target_url, 'source_name', null, 'entity_id', null) as item
    from public.system_notifications s
    left join public.system_notification_reads r on r.notification_id = s.id and r.user_id = auth.uid()
    where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
  )
  select coalesce(jsonb_agg(item order by sort_at desc), '[]'::jsonb)
  from (select item, sort_at from rows order by sort_at desc limit greatest(1, least(coalesce(p_limit, 50), 200))) recent;
$$;

create or replace function public.unread_notifications_count() returns int
language sql stable security definer set search_path = public as $$
  select (
    coalesce((select sum(n.count)::int from public.member_notifications n
      where n.user_id = auth.uid() and n.read_at is null), 0)
    + (select count(*)::int from public.system_notifications s
      where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
        and not exists (select 1 from public.system_notification_reads r
          where r.notification_id = s.id and r.user_id = auth.uid()))
  );
$$;

create function public.mark_notification_read(p_id text, p_system boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_system then
    insert into public.system_notification_reads(notification_id, user_id)
      select s.id, auth.uid() from public.system_notifications s
      where s.id = p_id::uuid and s.status = 'published'
        and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
    on conflict (notification_id, user_id) do nothing;
    return found;
  end if;
  update public.member_notifications set read_at = coalesce(read_at, now())
    where id = p_id::bigint and user_id = auth.uid();
  return found;
end;
$$;

create or replace function public.mark_notifications_read() returns int
language plpgsql security definer set search_path = public as $$
declare v_n int; v_system int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  update public.member_notifications set read_at = now() where user_id = auth.uid() and read_at is null;
  get diagnostics v_n = row_count;
  insert into public.system_notification_reads(notification_id, user_id)
    select s.id, auth.uid() from public.system_notifications s
    where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
      and not exists (select 1 from public.system_notification_reads r
        where r.notification_id = s.id and r.user_id = auth.uid())
  on conflict (notification_id, user_id) do nothing;
  get diagnostics v_system = row_count;
  return v_n + v_system;
end;
$$;

revoke execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notification_read(text, boolean), public.mark_notifications_read() from public, anon;
grant execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notification_read(text, boolean), public.mark_notifications_read() to authenticated;
$m0083$;
    raise notice '0083_notifications_admin : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0084_explorer_pour_toi.sql
do $zaya$
begin
  if to_regprocedure('public.my_viewed_profiles(integer)') is not null then
    raise notice '0084_explorer_pour_toi : déjà présente, ignorée';
  else
    execute $m0084$
-- Activités privées de l'onglet Explorer > Pour toi et repérage des nouveaux membres.
-- Les profils retournés restent limités à ceux qui sont visibles par le membre appelant.

insert into public.app_config (key, value, description, is_public)
values ('new_member_badge_days', '7'::jsonb, 'Nombre de jours pendant lesquels un nouveau profil porte la mention « vient de s’inscrire »', true)
on conflict (key) do nothing;

create index if not exists profile_views_viewer_recent_idx
  on public.profile_views (viewer, viewed_at desc);

create function public.my_viewed_profiles(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  with latest as (
    select distinct on (v.viewed) v.viewed, v.viewed_at
    from public.profile_views v
    where v.viewer = auth.uid() and v.viewed_at >= now() - interval '30 days'
    order by v.viewed, v.viewed_at desc
  )
  select p.id, p.display_name, public.age_of(p.birth_date), c.name, p.country_code, p.bio,
         p.marriage_horizon::text, coalesce(pr.label_fr, p.profession_other), p.languages, p.interests,
         p.verification_status = 'approved', public.is_premium(p.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         p.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
  from latest v
  join public.profiles p on p.id = v.viewed
  left join public.cities c on c.id = p.city_id
  left join public.professions pr on pr.id = p.profession_id
  where public.is_discoverable(p.id) and not public.blocked_between(auth.uid(), p.id)
  order by v.viewed_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

create function public.my_sent_likes_activity(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  select p.id, p.display_name, public.age_of(p.birth_date), c.name, p.country_code, p.bio,
         p.marriage_horizon::text, coalesce(pr.label_fr, p.profession_other), p.languages, p.interests,
         p.verification_status = 'approved', public.is_premium(p.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         p.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
  from public.interests i
  join public.profiles p on p.id = i.to_user
  left join public.cities c on c.id = p.city_id
  left join public.professions pr on pr.id = p.profession_id
  where i.from_user = auth.uid() and i.status in ('pending', 'accepted')
    and not public.blocked_between(i.from_user, i.to_user)
    and ((i.status = 'pending' and public.is_discoverable(p.id))
         or (i.status = 'accepted' and p.status = 'active'))
  order by i.created_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

create function public.my_sent_flowers(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, flower_note text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  select p.id, p.display_name, public.age_of(p.birth_date), c.name, p.country_code, p.bio,
         p.marriage_horizon::text, coalesce(pr.label_fr, p.profession_other), p.languages, p.interests,
         p.verification_status = 'approved', public.is_premium(p.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         i.flower_note,
         p.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
  from public.interests i
  join public.profiles p on p.id = i.to_user
  left join public.cities c on c.id = p.city_id
  left join public.professions pr on pr.id = p.profession_id
  where i.from_user = auth.uid() and i.is_flower and i.status in ('pending', 'accepted')
    and not public.blocked_between(i.from_user, i.to_user)
    and ((i.status = 'pending' and public.is_discoverable(p.id))
         or (i.status = 'accepted' and p.status = 'active'))
  order by i.flower_at desc nulls last, i.created_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

create function public.my_new_members(p_limit int default 30)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  with me as (
    select p.*, s.confession as my_confession, public.age_of(p.birth_date) as my_age
    from public.profiles p
    left join public.profile_sensitive s on s.user_id = p.id
    where p.id = auth.uid() and p.status = 'active' and p.account_type = 'candidate'
  )
  select c.id, c.display_name, public.age_of(c.birth_date), ci.name, c.country_code, c.bio,
         c.marriage_horizon::text, coalesce(pr.label_fr, c.profession_other), c.languages, c.interests,
         c.verification_status = 'approved', public.is_premium(c.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         true
  from me
  join public.profiles c on c.id <> me.id
  left join public.discovery_preferences mp on mp.user_id = me.id
  left join public.discovery_preferences cp on cp.user_id = c.id
  left join public.profile_sensitive cs on cs.user_id = c.id
  left join public.cities ci on ci.id = c.city_id
  left join public.professions pr on pr.id = c.profession_id
  where public.is_discoverable(c.id)
    and c.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
    and c.gender = me.seeking_gender and c.seeking_gender = me.gender
    and public.age_of(c.birth_date) between coalesce(mp.age_min, 18) and coalesce(mp.age_max, 99)
    and me.my_age between coalesce(cp.age_min, 18) and coalesce(cp.age_max, 99)
    and c.country_code = any (coalesce(mp.country_codes, array[me.country_code]))
    and me.country_code = any (coalesce(cp.country_codes, array[c.country_code]))
    and public.confession_ok(mp.confession_mode, mp.confessions, me.my_confession, cs.confession)
    and public.confession_ok(cp.confession_mode, cp.confessions, cs.confession, me.my_confession)
    and not public.blocked_between(me.id, c.id)
    and not exists (select 1 from public.interests i where i.from_user = me.id and i.to_user = c.id)
    and not exists (select 1 from public.passes x where x.from_user = me.id and x.to_user = c.id)
    and not exists (select 1 from public.matches m where m.user_a = least(me.id, c.id) and m.user_b = greatest(me.id, c.id))
    and (not c.incognito or exists (select 1 from public.interests i where i.from_user = c.id and i.to_user = me.id))
  order by c.created_at desc
  limit greatest(1, least(coalesce(p_limit, 30), 50));
end;
$$;

revoke execute on function public.my_viewed_profiles(int) from public, anon;
revoke execute on function public.my_sent_likes_activity(int) from public, anon;
revoke execute on function public.my_sent_flowers(int) from public, anon;
revoke execute on function public.my_new_members(int) from public, anon;
grant execute on function public.my_viewed_profiles(int) to authenticated;
grant execute on function public.my_sent_likes_activity(int) to authenticated;
grant execute on function public.my_sent_flowers(int) to authenticated;
grant execute on function public.my_new_members(int) to authenticated;
$m0084$;
    raise notice '0084_explorer_pour_toi : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0085_derniere_connexion_matchs.sql
do $zaya$
begin
  if to_regprocedure('public.my_match_last_seen(uuid[])') is not null then
    raise notice '0085_derniere_connexion_matchs : déjà présente, ignorée';
  else
    execute $m0085$
-- Dernière connexion réservée aux matchs avec consentement réciproque.
-- La politique 0070 reste applicable : les deux membres doivent avoir activé « Afficher mon activité ».
create function public.my_match_last_seen(p_user_ids uuid[])
returns table (user_id uuid, last_active_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if coalesce(cardinality(p_user_ids), 0) > 200 then raise exception 'TOO_MANY_PROFILES'; end if;
  if coalesce(cardinality(p_user_ids), 0) = 0 then return; end if;

  return query
  select other.id, other.last_active_at
  from public.matches m
  join public.profiles other on other.id = case when m.user_a = v_me then m.user_b else m.user_a end
  join public.profiles me on me.id = v_me
  where v_me in (m.user_a, m.user_b)
    and m.ended_at is null
    and other.id = any(p_user_ids)
    and other.status = 'active'
    and other.show_online
    and me.show_online
    and not public.blocked_between(m.user_a, m.user_b);
end;
$$;

revoke execute on function public.my_match_last_seen(uuid[]) from public, anon;
grant execute on function public.my_match_last_seen(uuid[]) to authenticated;
$m0085$;
    raise notice '0085_derniere_connexion_matchs : appliquée';
  end if;
end $zaya$;

commit;
