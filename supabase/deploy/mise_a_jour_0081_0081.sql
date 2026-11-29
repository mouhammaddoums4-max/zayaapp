-- ZAYA — MISE À JOUR : migration 0081 (historique des profils consultes dans Mariage).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.swipe_events') is null then raise exception 'La migration 0016 (historique des swipes) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0081_exploration_historique.sql
do $zaya$
begin
  if to_regprocedure('public.my_explore_history(integer)') is not null then
    raise notice '0081_exploration_historique : déjà présente, ignorée';
  else
    execute $m0081$
-- Historique privé des profils traités dans Mariage.
-- Le client ne lit jamais swipe_events directement ; les profils masqués, suspendus ou bloqués sont exclus.

create function public.my_explore_history(p_limit int default 100)
returns table (
  id uuid,
  display_name text,
  age int,
  city text,
  bio text,
  marriage_horizon text,
  profession text,
  languages text[],
  interests text[],
  is_verified boolean,
  is_premium boolean,
  photo_path text,
  action text,
  swiped_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  with latest as (
    select distinct on (e.target_id) e.target_id, e.action, e.created_at
    from public.swipe_events e
    where e.user_id = v_me
    order by e.target_id, e.created_at desc, e.id desc
  )
  select p.id,
         p.display_name,
         public.age_of(p.birth_date),
         c.name,
         p.bio,
         p.marriage_horizon::text,
         coalesce(pr.label_fr, p.profession_other),
         p.languages,
         p.interests,
         true,
         public.is_premium(p.id),
         (select ph.storage_path
          from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id
          limit 1),
         latest.action,
         latest.created_at
  from latest
  join public.profiles p on p.id = latest.target_id
  left join public.cities c on c.id = p.city_id
  left join public.professions pr on pr.id = p.profession_id
  where public.is_discoverable(p.id)
    and not public.blocked_between(v_me, p.id)
  order by latest.created_at desc
  limit greatest(1, least(coalesce(p_limit, 100), 100));
end;
$$;

revoke execute on function public.my_explore_history(int) from public, anon;
grant execute on function public.my_explore_history(int) to authenticated;
$m0081$;
    raise notice '0081_exploration_historique : appliquée';
  end if;
end $zaya$;

commit;
