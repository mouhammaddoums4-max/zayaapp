-- ZAYA — MISE À JOUR : migration 0142 (membres visibles du Foyer).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.community_guard(boolean)') is null or to_regprocedure('public.is_discoverable(uuid)') is null then raise exception 'Les migrations 0006 et 0127 (Foyer et visibilité des profils) doivent d''abord être appliquées.'; end if;
end $zaya$;

-- ═════════════════════════════ 0142_foyer_member_circles.sql
do $zaya$
begin
  if to_regprocedure('public.foyer_members(integer)') is not null then
    raise notice '0142_foyer_member_circles : déjà présente, ignorée';
  else
    execute $m0142$
-- Expose les membres que le lecteur est autorisé à voir dans les pastilles du Foyer.
create or replace function public.foyer_members(p_limit integer default 20)
returns table (id uuid, display_name text, is_verified boolean, photo_path text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me public.profiles := public.community_guard(false);
begin
  return query
  select p.id,
         p.display_name,
         p.verification_status = 'approved',
         (select ph.storage_path
            from public.profile_photos ph
           where ph.user_id = p.id
             and ph.moderation = 'approved'
             and ph.visibility = 'public'
           order by ph.position
           limit 1)
    from public.profiles p
   where p.id <> v_me.id
     and public.is_discoverable(p.id)
     and not public.blocked_between(v_me.id, p.id)
     and (not p.incognito or exists (
       select 1 from public.interests i where i.from_user = p.id and i.to_user = v_me.id
     ))
     and exists (
       select 1 from public.profile_photos ph
        where ph.user_id = p.id
          and ph.moderation = 'approved'
          and ph.visibility = 'public'
     )
   order by p.last_active_at desc
   limit least(greatest(coalesce(p_limit, 20), 1), 50);
end;
$$;

revoke execute on function public.foyer_members(integer) from public, anon;
grant execute on function public.foyer_members(integer) to authenticated;
$m0142$;
    raise notice '0142_foyer_member_circles : appliquée';
  end if;
end $zaya$;

commit;
