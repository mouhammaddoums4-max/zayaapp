-- ZAYA — MISE À JOUR : migration 0100 (Zaya Destiny et Magic, administration et retrait de Communauté).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.discovery_feed(integer)') is null or to_regprocedure('public.complete_presence_check()') is null then raise exception 'Les migrations de découverte et de vérification locale doivent d''abord être appliquées.'; end if;
  if to_regclass('public.zaya_events') is null or to_regclass('public.system_notifications') is null then raise exception 'Les migrations 0082 et 0083 (événements et notifications admin) doivent d''abord être appliquées.'; end if;
end $zaya$;

-- ═════════════════════════════ 0100_destiny_magic_admin_community_retirement.sql
do $zaya$
begin
  if to_regprocedure('public.destiny_recommendations(jsonb,integer)') is not null
    and to_regprocedure('public.admin_update_runtime_config(text,jsonb)') is not null
    and exists (select 1 from public.app_config where key = 'community_enabled' and value = 'false'::jsonb) then
    raise notice '0100_destiny_magic_admin_community_retirement : déjà présente, ignorée';
  else
    execute $m0100$
-- ZAYA Destiny/Magic: recommandations explicables, configuration admin, retrait de Communauté.
-- Les recommandations réutilisent le fil sécurisé (réciprocité, visibilité, blocages, photos approuvées).
-- Aucun attribut sensible ni score déduit n'entre dans le classement.

insert into public.app_config (key, value, description, is_public) values
  ('community_enabled', 'false'::jsonb, 'Communauté retirée de l’application ; son historique est conservé', true),
  ('destiny_enabled', 'true'::jsonb, 'Activer les recommandations Zaya Destiny', true),
  ('magic_enabled', 'true'::jsonb, 'Activer l’assistant vocal et textuel Magic', true),
  ('destiny_max_profiles', '5'::jsonb, 'Nombre maximal de profils réels proposés par Destiny (1 à 5)', true),
  ('destiny_weights', '{"same_city":20,"soon":30,"interest":10,"language":5}'::jsonb,
    'Poids internes des critères explicites non sensibles de Destiny', false)
on conflict (key) do update set value = excluded.value, description = excluded.description,
  is_public = excluded.is_public, updated_at = now();

-- Les publications historiques sont conservées ; les endpoints destinés aux membres sont désactivés.
revoke execute on function public.list_communities() from public, anon, authenticated;
revoke execute on function public.join_community(uuid) from public, anon, authenticated;
revoke execute on function public.leave_community(uuid) from public, anon, authenticated;
revoke execute on function public.set_community_notifications(uuid, public.community_notif_level) from public, anon, authenticated;
revoke execute on function public.community_feed(uuid, timestamptz, integer) from public, anon, authenticated;
revoke execute on function public.community_post(uuid) from public, anon, authenticated;
revoke execute on function public.saved_community_posts(timestamptz, integer) from public, anon, authenticated;
revoke execute on function public.post_comments(uuid) from public, anon, authenticated;
revoke execute on function public.create_post(uuid, public.post_kind, text) from public, anon, authenticated;
revoke execute on function public.edit_post(uuid, text) from public, anon, authenticated;
revoke execute on function public.delete_post(uuid) from public, anon, authenticated;
revoke execute on function public.set_post_comments(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.react_to_post(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.save_post(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.hide_post(uuid) from public, anon, authenticated;
revoke execute on function public.add_comment(uuid, text) from public, anon, authenticated;
revoke execute on function public.edit_comment(uuid, text) from public, anon, authenticated;
revoke execute on function public.delete_comment(uuid) from public, anon, authenticated;
revoke execute on function public.report_post(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.report_comment(uuid, text, text) from public, anon, authenticated;

create or replace function public.destiny_recommendations(
  p_criteria jsonb default '{}'::jsonb,
  p_limit integer default 5
) returns table (
  id uuid, display_name text, age integer, city text, country_code text, bio text,
  marriage_horizon text, profession text, languages text[], interests text[],
  is_verified boolean, is_premium boolean, photo_path text, reasons text[]
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me public.profiles%rowtype;
  v_weights jsonb;
  v_interests text[] := '{}'::text[];
  v_limit integer;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.cfg_bool('destiny_enabled', true) then raise exception 'DESTINY_DISABLED'; end if;
  if coalesce(jsonb_typeof(p_criteria), '') <> 'object' then raise exception 'INVALID_CRITERIA'; end if;
  if (p_criteria ? 'nearby' and jsonb_typeof(p_criteria -> 'nearby') <> 'boolean')
     or (p_criteria ? 'marriage_soon' and jsonb_typeof(p_criteria -> 'marriage_soon') <> 'boolean')
     or (p_criteria ? 'interests' and jsonb_typeof(p_criteria -> 'interests') <> 'array') then
    raise exception 'INVALID_CRITERIA';
  end if;
  if p_criteria ? 'interests' and jsonb_array_length(p_criteria -> 'interests') > 5 then
    raise exception 'INVALID_CRITERIA';
  end if;
  if p_criteria ? 'interests' and exists (
    select 1 from jsonb_array_elements_text(p_criteria -> 'interests') x(value)
    where char_length(btrim(x.value)) not between 1 and 40
  ) then raise exception 'INVALID_CRITERIA'; end if;

  select p.* into v_me from public.profiles p
   where p.id = auth.uid() and p.account_type = 'candidate' and p.status = 'active'
     and p.presence_checked_at is not null;
  if not found then raise exception 'ACCOUNT_NOT_READY'; end if;
  if p_criteria ? 'interests' then
    select coalesce(array_agg(lower(btrim(x.value))), '{}'::text[]) into v_interests
      from jsonb_array_elements_text(p_criteria -> 'interests') x(value);
  end if;
  select value into v_weights from public.app_config where key = 'destiny_weights';
  v_weights := coalesce(v_weights, '{"same_city":20,"soon":30,"interest":10,"language":5}'::jsonb);
  v_limit := least(greatest(coalesce(p_limit, 5), 1), greatest(1, least(public.cfg_int('destiny_max_profiles', 5), 5)));

  return query
  with feed as (select d.* from public.discovery_feed(50) d),
  candidates as (
    select f.*, c.city_id, c.last_active_at,
      (select count(*)::integer from unnest(coalesce(f.interests, '{}'::text[])) i
        where i = any(coalesce(v_me.interests, '{}'::text[]))) as shared_interests,
      (select count(*)::integer from unnest(coalesce(f.languages, '{}'::text[])) l
        where l = any(coalesce(v_me.languages, '{}'::text[]))) as shared_languages,
      exists (select 1 from unnest(coalesce(f.interests, '{}'::text[])) i where lower(i) = any(v_interests))
        as requested_interest
    from feed f join public.profiles c on c.id = f.id
  ), ranked as (
    select c.*,
      least(100,
        (case when v_me.city_id is not null and c.city_id = v_me.city_id
          then coalesce((v_weights ->> 'same_city')::integer, 20) else 0 end)
        + (case when c.marriage_horizon::text = 'soon'
          then coalesce((v_weights ->> 'soon')::integer, 30) else 0 end)
        + least(c.shared_interests, 3) * coalesce((v_weights ->> 'interest')::integer, 10)
        + least(c.shared_languages, 2) * coalesce((v_weights ->> 'language')::integer, 5)
      ) as score,
      array_remove(array[
        case when v_me.city_id is not null and c.city_id = v_me.city_id then 'Même commune' end,
        case when c.marriage_horizon::text = 'soon' then 'Projet de mariage à court terme' end,
        (select 'Centre d’intérêt partagé : ' || string_agg(x.interest, ', ' order by x.interest)
          from (select i as interest from unnest(coalesce(c.interests, '{}'::text[])) i
                where i = any(coalesce(v_me.interests, '{}'::text[])) order by i limit 2) x),
        (select 'Langue en commun : ' || string_agg(x.language, ', ' order by x.language)
          from (select l as language from unnest(coalesce(c.languages, '{}'::text[])) l
                where l = any(coalesce(v_me.languages, '{}'::text[])) order by l limit 2) x)
      ], null)::text[] as explanations
    from candidates c
    where (not coalesce((p_criteria ->> 'nearby')::boolean, false)
           or (v_me.city_id is not null and c.city_id = v_me.city_id))
      and (not coalesce((p_criteria ->> 'marriage_soon')::boolean, false)
           or c.marriage_horizon::text = 'soon')
      and (cardinality(v_interests) = 0 or c.requested_interest)
  )
  select r.id, r.display_name, r.age, r.city, r.country_code, r.bio,
         r.marriage_horizon::text, r.profession, r.languages, r.interests,
         r.is_verified, r.is_premium, r.photo_path, r.explanations
  from ranked r
  order by r.score desc, r.last_active_at desc, r.id
  limit v_limit;
end;
$$;
revoke execute on function public.destiny_recommendations(jsonb, integer) from public, anon;
grant execute on function public.destiny_recommendations(jsonb, integer) to authenticated;

create or replace function public.admin_get_runtime_config() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then raise exception 'FORBIDDEN'; end if;
  return coalesce((select jsonb_object_agg(c.key, c.value) from public.app_config c
    where c.key = any(array['community_enabled', 'destiny_enabled', 'magic_enabled', 'destiny_max_profiles',
      'destiny_weights', 'flowers_enabled', 'flower_compliments_enabled', 'flowers_per_day'])), '{}'::jsonb);
end;
$$;
revoke execute on function public.admin_get_runtime_config() from public, anon;
grant execute on function public.admin_get_runtime_config() to authenticated;

create or replace function public.admin_update_runtime_config(p_key text, p_value jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_old jsonb;
  v_public boolean;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then raise exception 'FORBIDDEN'; end if;
  if p_key in ('destiny_enabled', 'magic_enabled', 'flowers_enabled', 'flower_compliments_enabled') then
    if jsonb_typeof(p_value) <> 'boolean' then raise exception 'INVALID_CONFIG'; end if;
    v_public := true;
  elsif p_key = 'destiny_max_profiles' then
    if jsonb_typeof(p_value) <> 'number' or (p_value #>> '{}')::integer not between 1 and 5 then
      raise exception 'INVALID_CONFIG';
    end if;
    v_public := true;
  elsif p_key = 'flowers_per_day' then
    if jsonb_typeof(p_value) <> 'number' or (p_value #>> '{}')::integer not between 0 and 50 then
      raise exception 'INVALID_CONFIG';
    end if;
    v_public := true;
  elsif p_key = 'destiny_weights' then
    if jsonb_typeof(p_value) <> 'object'
       or exists (select 1 from jsonb_each(p_value) x(key, value)
         where x.key not in ('same_city', 'soon', 'interest', 'language')
           or jsonb_typeof(x.value) <> 'number' or (x.value #>> '{}')::integer not between 0 and 100)
       or not (p_value ? 'same_city' and p_value ? 'soon' and p_value ? 'interest' and p_value ? 'language')
       or ((p_value ->> 'same_city')::integer + (p_value ->> 'soon')::integer
         + (p_value ->> 'interest')::integer + (p_value ->> 'language')::integer) = 0 then
      raise exception 'INVALID_CONFIG';
    end if;
    v_public := false;
  else
    raise exception 'CONFIG_KEY_NOT_ALLOWED';
  end if;
  select value into v_old from public.app_config where key = p_key;
  insert into public.app_config(key, value, description, is_public, updated_at, updated_by)
    values (p_key, p_value, 'Réglage Destiny/Magic validé par l’administration', v_public, now(), auth.uid())
  on conflict (key) do update set value = excluded.value, is_public = excluded.is_public,
    updated_at = now(), updated_by = auth.uid();
  perform public.write_audit('runtime_config.update', 'app_config', p_key, v_old, p_value, null);
end;
$$;
revoke execute on function public.admin_update_runtime_config(text, jsonb) from public, anon;
grant execute on function public.admin_update_runtime_config(text, jsonb) to authenticated;

create or replace function public.admin_list_events(p_limit integer default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_events() then raise exception 'FORBIDDEN'; end if;
  return coalesce((select jsonb_agg(to_jsonb(e) order by e.starts_at desc) from (
    select id, title, category, description, city, country_code, starts_at, poster_url, ticket_price_gnf,
      capacity, reserved_count, promo_code, promo_percent, promo_limit, status
    from public.zaya_events order by starts_at desc limit greatest(1, least(coalesce(p_limit, 100), 200))
  ) e), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_events(integer) from public, anon;
grant execute on function public.admin_list_events(integer) to authenticated;

create or replace function public.admin_list_system_notifications(p_limit integer default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  return coalesce((select jsonb_agg(to_jsonb(s) order by s.starts_at desc) from (
    select id, kind, title, body, target_url, starts_at, ends_at, status, created_at
    from public.system_notifications order by starts_at desc limit greatest(1, least(coalesce(p_limit, 100), 200))
  ) s), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_system_notifications(integer) from public, anon;
grant execute on function public.admin_list_system_notifications(integer) to authenticated;
$m0100$;
    raise notice '0100_destiny_magic_admin_community_retirement : appliquée';
  end if;
end $zaya$;

commit;
