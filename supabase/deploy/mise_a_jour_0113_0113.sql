-- ZAYA — MISE À JOUR : migration 0113 (activation des appels audio et video LiveKit).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.app_config') is null then raise exception 'Le registre de configuration ZAYA doit d''abord etre applique.'; end if;
end $zaya$;

-- ═════════════════════════════ 0113_activate_livekit_calls.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'calls_enabled' and value = 'true'::jsonb) then
    raise notice '0113_activate_livekit_calls : déjà présente, ignorée';
  else
    execute $m0113$
-- Active les appels audio et vidéo via le fournisseur LiveKit déjà configuré en secrets Edge.
-- L'autorisation des deux participants et du match actif reste vérifiée par livekit-token.
insert into public.app_config (key, value, description, is_public)
values ('calls_enabled', 'true'::jsonb, 'Autoriser les appels audio/vidéo sécurisés via LiveKit', true)
on conflict (key) do update set value = excluded.value, is_public = excluded.is_public;
$m0113$;
    raise notice '0113_activate_livekit_calls : appliquée';
  end if;
end $zaya$;

commit;
