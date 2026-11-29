-- ZAYA — MISE À JOUR : migration 0087 (preferences personnelles des notifications push).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.member_push_tokens') is null then raise exception 'La mise a jour 0060 a 0065 doit d''abord etre appliquee.'; end if;
  if to_regclass('public.member_notifications') is null then raise exception 'La migration 0072 (historique des notifications) doit d''abord etre appliquee.'; end if;
  if to_regclass('public.system_notifications') is null then raise exception 'La migration 0083 (notifications systeme) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0087_notification_preferences.sql
do $zaya$
begin
  if to_regclass('public.member_notification_preferences') is not null then
    raise notice '0087_notification_preferences : déjà présente, ignorée';
  else
    execute $m0087$
-- 0087 : preferences de notifications push par membre.
-- Les préférences coupent uniquement les alertes push ; l'historique reste consultable dans ZAYA.

create table public.member_notification_preferences (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  push_enabled boolean not null default true,
  categories jsonb not null default '{"message":true,"match":true,"like":true,"visit":true,"premium":true}'::jsonb,
  updated_at timestamptz not null default now(),
  constraint member_notification_preferences_categories_object check (jsonb_typeof(categories) = 'object')
);
alter table public.member_notification_preferences enable row level security;
revoke all on public.member_notification_preferences from public, anon, authenticated;

create function public.my_notification_preferences() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_me uuid := auth.uid(); v_preferences public.member_notification_preferences;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  insert into public.member_notification_preferences(user_id) values (v_me) on conflict (user_id) do nothing;
  select * into v_preferences from public.member_notification_preferences where user_id = v_me;
  return jsonb_build_object('push_enabled', v_preferences.push_enabled, 'categories', v_preferences.categories);
end;
$$;

create function public.save_my_notification_preferences(p_push_enabled boolean, p_categories jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_allowed text[] := array['message','match','like','visit','premium'];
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
  if v_count <> cardinality(v_allowed) or v_invalid <> 0
     or not (p_categories ?& v_allowed) then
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

revoke execute on function public.my_notification_preferences(),
  public.save_my_notification_preferences(boolean, jsonb) from public, anon;
grant execute on function public.my_notification_preferences(),
  public.save_my_notification_preferences(boolean, jsonb) to authenticated;

-- Nombre destiné au badge Android, appelé uniquement par la fonction Edge avec service_role.
create function public.unread_notifications_count_for(p_user uuid) returns int
language plpgsql stable security definer set search_path = public as $$
begin
  if current_setting('request.jwt.claim.role', true) is distinct from 'service_role' then raise exception 'FORBIDDEN'; end if;
  if p_user is null then raise exception 'INVALID_USER'; end if;
  return coalesce((
    select sum(n.count)::int from public.member_notifications n
    where n.user_id = p_user and n.read_at is null
  ), 0) + coalesce((
    select count(*)::int from public.system_notifications s
    where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
      and not exists (select 1 from public.system_notification_reads r
        where r.notification_id = s.id and r.user_id = p_user)
  ), 0);
end;
$$;
revoke execute on function public.unread_notifications_count_for(uuid) from public, anon, authenticated;
grant execute on function public.unread_notifications_count_for(uuid) to service_role;
$m0087$;
    raise notice '0087_notification_preferences : appliquée';
  end if;
end $zaya$;

commit;
