-- ZAYA — MISE À JOUR : migration 0091 (profils compatibles de la même commune dans Pour toi).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.discovery_feed(integer)') is null then raise exception 'Les migrations de découverte de base doivent d''''abord être appliquées.'; end if;
end $zaya$;

-- ═════════════════════════════ 0091_profils_proches.sql
do $zaya$
begin
  if to_regprocedure('public.discovery_feed_nearby(integer)') is not null then
    raise notice '0091_profils_proches : déjà présente, ignorée';
  else
    execute $m0091$
-- Fil de profils proches : mêmes règles d'éligibilité et de sécurité que discovery_feed,
-- avec une priorité stricte à la commune du membre (indépendante de son filtre de ville unilatéral).

create function public.discovery_feed_nearby(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text,
  marriage_horizon public.marriage_horizon, profession text, languages text[], interests text[],
  is_verified boolean, is_premium boolean, photo_path text
)
language sql stable security definer set search_path = public as $$
  with me as (
    select p.*, s.confession as my_confession, public.age_of(p.birth_date) as my_age,
           public.is_premium(p.id) as my_premium
    from public.profiles p
    left join public.profile_sensitive s on s.user_id = p.id
    where p.id = auth.uid() and p.status = 'active' and p.account_type = 'candidate'
  )
  select c.id, c.display_name, public.age_of(c.birth_date), ci.name, c.country_code, c.bio,
         c.marriage_horizon, coalesce(pr.label_fr, c.profession_other), c.languages, c.interests,
         c.verification_status = 'approved', public.is_premium(c.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position limit 1)
  from me
  join public.profiles c on c.id <> me.id and c.city_id = me.city_id
  left join public.discovery_preferences mp on mp.user_id = me.id
  left join public.discovery_preferences cp on cp.user_id = c.id
  left join public.profile_sensitive cs on cs.user_id = c.id
  left join public.cities ci on ci.id = c.city_id
  left join public.professions pr on pr.id = c.profession_id
  where public.is_discoverable(c.id)
    and c.gender = me.seeking_gender and c.seeking_gender = me.gender
    and public.age_of(c.birth_date) between coalesce(mp.age_min, 18) and coalesce(mp.age_max, 99)
    and me.my_age between coalesce(cp.age_min, 18) and coalesce(cp.age_max, 99)
    and c.country_code = any (coalesce(mp.country_codes, array[me.country_code]))
    and me.country_code = any (coalesce(cp.country_codes, array[c.country_code]))
    and public.confession_ok(mp.confession_mode, mp.confessions, me.my_confession, cs.confession)
    and public.confession_ok(cp.confession_mode, cp.confessions, cs.confession, me.my_confession)
    and (not me.my_premium or (
          (coalesce(cardinality(mp.languages), 0) = 0 or c.languages && mp.languages)
      and (coalesce(cardinality(mp.marriage_horizons), 0) = 0 or c.marriage_horizon = any (mp.marriage_horizons))
      and (coalesce(cardinality(mp.marital_statuses), 0) = 0 or c.marital_status = any (mp.marital_statuses))
      and (coalesce(cardinality(mp.education_keys), 0) = 0 or c.education_key = any (mp.education_keys))
      and (mp.children_max is null or c.children_count <= mp.children_max)
    ))
    and not public.blocked_between(me.id, c.id)
    and not exists (select 1 from public.interests i where i.from_user = me.id and i.to_user = c.id)
    and not exists (select 1 from public.passes x where x.from_user = me.id and x.to_user = c.id)
    and not exists (
      select 1 from public.matches m
      where m.user_a = least(me.id, c.id) and m.user_b = greatest(me.id, c.id)
    )
    and (not c.incognito or exists (
      select 1 from public.interests i where i.from_user = c.id and i.to_user = me.id
    ))
  order by c.last_active_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 50));
$$;

revoke execute on function public.discovery_feed_nearby(int) from public, anon;
grant execute on function public.discovery_feed_nearby(int) to authenticated;
$m0091$;
    raise notice '0091_profils_proches : appliquée';
  end if;
end $zaya$;

commit;
