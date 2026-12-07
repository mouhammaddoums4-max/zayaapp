-- ZAYA — MISE À JOUR : migration 0138 (fil unique du Foyer).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.posts') is null or to_regclass('public.app_config') is null then raise exception 'La base ZAYA doit etre installee avant cette mise a jour.'; end if;
  if to_regprocedure('public.post_query(uuid,uuid,uuid,boolean,boolean,timestamp with time zone,integer)') is null then raise exception 'La migration 0006 (publications du Foyer) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0138_foyer_fil_unique.sql
do $zaya$
begin
  if undefined then
    raise notice '0138_foyer_fil_unique : déjà présente, ignorée';
  else
    execute $m0138$
-- Foyer : un seul fil public, sans filtrage par communautÃ© suivie (demande du propriÃ©taire).
-- Les contrÃ´les de visibilitÃ©, de blocage et de modÃ©ration restent dans post_query/post_visible.
create or replace function community_feed(
  p_community uuid default null,
  p_before timestamptz default null,
  p_limit int default 20
)
returns table (
  post_id uuid, community_id uuid, community_name text, author_id uuid, author_name text, author_verified boolean,
  kind post_kind, body text, comments_enabled boolean, created_at timestamptz, edited boolean,
  reaction_count int, comment_count int, reacted boolean, saved boolean, is_mine boolean
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_me profiles := community_guard(false);
begin
  return query select * from post_query(v_me.id, null, p_community, false, false, p_before, p_limit);
end;
$$;
$m0138$;
    raise notice '0138_foyer_fil_unique : appliquée';
  end if;
end $zaya$;

commit;
