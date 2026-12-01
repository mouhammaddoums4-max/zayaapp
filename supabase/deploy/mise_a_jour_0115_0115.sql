-- ZAYA — MISE À JOUR : migration 0115 (correction du statut de vérification dans les visites de profil).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.my_profile_visitors(integer)') is null then raise exception 'La migration 0080 des visites de profil doit d''abord être appliquée.'; end if;
end $zaya$;

-- ═════════════════════════════ 0115_fix_profile_visitors_verification_status.sql
do $zaya$
begin
  if position('verification_status = ''approved''' in pg_get_functiondef('public.my_profile_visitors(integer)'::regprocedure)) > 0 then
    raise notice '0115_fix_profile_visitors_verification_status : déjà présente, ignorée';
  else
    execute $m0115$
-- Corrige la valeur d'enum utilisée par la liste des personnes ayant visité le profil.
-- La valeur valide est `approved` (et non `verified`).

create or replace function public.my_profile_visitors(p_limit int default 50)
returns table (
  id uuid,
  display_name text,
  age int,
  city text,
  is_verified boolean,
  is_premium boolean,
  photo_path text,
  viewed_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_premium(auth.uid()) then raise exception 'PREMIUM_REQUIRED'; end if;

  return query
    select p.id,
           p.display_name,
           public.age_of(p.birth_date),
           c.name,
           p.verification_status = 'approved',
           public.is_premium(p.id),
           (select ph.storage_path
            from public.profile_photos ph
            where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
            order by ph.position limit 1),
           latest.viewed_at
    from (
      select distinct on (v.viewer) v.viewer, v.viewed_at
      from public.profile_views v
      join public.profiles visitor on visitor.id = v.viewer
      where v.viewed = auth.uid()
        and not v.discreet
        and not visitor.discreet_browsing
        and v.viewed_at >= now() - interval '30 days'
        and public.is_discoverable(v.viewer)
        and not public.blocked_between(v.viewer, auth.uid())
      order by v.viewer, v.viewed_at desc
    ) latest
    join public.profiles p on p.id = latest.viewer
    left join public.cities c on c.id = p.city_id
    order by latest.viewed_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

revoke execute on function public.my_profile_visitors(int) from public, anon;
grant execute on function public.my_profile_visitors(int) to authenticated;
$m0115$;
    raise notice '0115_fix_profile_visitors_verification_status : appliquée';
  end if;
end $zaya$;

commit;
