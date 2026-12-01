-- ZAYA — MISE À JOUR : migrations 0108 et 0109 (anglais et préparation serveur des appels LiveKit).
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

-- ═════════════════════════════ 0108_activate_english_interface.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'active_languages' and value @> '["en"]'::jsonb) then
    raise notice '0108_activate_english_interface : déjà présente, ignorée';
  else
    execute $m0108$
-- Active l'interface anglaise sans retirer les autres langues configurées.
insert into public.app_config (key, value, description, is_public)
values ('active_languages', '["fr", "en"]'::jsonb, 'Langues disponibles dans l''application', true)
on conflict (key) do nothing;

update public.app_config config
set value = (
  select jsonb_agg(to_jsonb(language) order by language)
  from (
    select distinct item as language
    from jsonb_array_elements_text(
      case when jsonb_typeof(config.value) = 'array' then config.value else '[]'::jsonb end
    ) as existing(item)
    union all select 'fr'
    union all select 'en'
  ) enabled
)
where config.key = 'active_languages';
$m0108$;
    raise notice '0108_activate_english_interface : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0109_livekit_call_runtime.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'calls_enabled') then
    raise notice '0109_livekit_call_runtime : déjà présente, ignorée';
  else
    execute $m0109$
-- Configure l'activation serveur des appels. Ils restent désactivés tant que les frais d'usage
-- et les paramètres opérationnels ne sont pas validés par le propriétaire.
insert into public.app_config (key, value, description, is_public)
values ('calls_enabled', 'false'::jsonb, 'Autoriser les appels audio/vidéo sécurisés via LiveKit', true)
on conflict (key) do nothing;
$m0109$;
    raise notice '0109_livekit_call_runtime : appliquée';
  end if;
end $zaya$;

commit;
