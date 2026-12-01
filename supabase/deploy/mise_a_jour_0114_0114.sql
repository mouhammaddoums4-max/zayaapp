-- ZAYA — MISE À JOUR : migration 0114 (retrait de Destiny et de son RPC).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.destiny_recommendations(jsonb,integer)') is null then raise exception 'La fonction Destiny attendue est introuvable.'; end if;
end $zaya$;

-- ═════════════════════════════ 0114_retire_destiny.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'destiny_enabled' and value = 'false'::jsonb) and not has_function_privilege('authenticated', 'public.destiny_recommendations(jsonb,integer)', 'EXECUTE') then
    raise notice '0114_retire_destiny : déjà présente, ignorée';
  else
    execute $m0114$
-- Retire l'assistant Destiny et son RPC côté serveur ; Zaya+ reste un onglet produit distinct.
insert into public.app_config (key, value, description, is_public)
values
  ('destiny_enabled', 'false'::jsonb, 'Fonction Destiny retirée de l’application', true),
  ('magic_enabled', 'false'::jsonb, 'Ancienne boule Destiny désactivée', true)
on conflict (key) do update set value = excluded.value, description = excluded.description, is_public = excluded.is_public;

revoke execute on function public.destiny_recommendations(jsonb, integer) from public, anon, authenticated;
$m0114$;
    raise notice '0114_retire_destiny : appliquée';
  end if;
end $zaya$;

commit;
