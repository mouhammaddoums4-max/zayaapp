-- ZAYA — MISE À JOUR : migration 0088 (initialisation des espaces CommunautÃ© sans changement de modÃ©ration des photos).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.communities') is null then raise exception 'La mise Ã  jour 0006 (CommunautÃ©) doit d''abord Ãªtre appliquÃ©e.'; end if;
end $zaya$;

-- ═════════════════════════════ 0088_community_bootstrap.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'community_enabled' and value = 'true'::jsonb)
    and exists (select 1 from public.communities where slug = 'langues-regions') then
    raise notice '0088_community_bootstrap : déjà présente, ignorée';
  else
    execute $m0088$
-- Préproduction : rendre les espaces communautaires disponibles sans publier de faux contenus.
-- Les membres et les modérateurs créent les publications ; seules les catégories sont initialisées ici.

insert into public.app_config (key, value, description, is_public)
values
  ('community_enabled', 'true'::jsonb, 'Communauté activée en préproduction', true),
  ('community_post_requires_verification', 'true'::jsonb, 'Profil vérifié exigé pour publier dans la communauté', true),
  ('community_posts_per_day', '5'::jsonb, 'Nombre maximal de publications par membre et par 24 h', true),
  ('community_comments_per_hour', '20'::jsonb, 'Nombre maximal de commentaires par membre et par heure', true)
on conflict (key) do update set
  value = excluded.value,
  description = excluded.description,
  is_public = excluded.is_public;

insert into public.communities (slug, name, description, icon, position) values
  ('preparation-mariage', 'Préparation au mariage',
   'Les questions à se poser, les étapes, les sujets à aborder avant de s’engager.', 'favorite', 1),
  ('vie-de-couple', 'Communication et vie de couple',
   'Écoute, désaccords, respect : partager ce qui aide à construire une relation solide.', 'forum', 2),
  ('conseils-experiences', 'Conseils et expériences',
   'Rencontres, premiers rendez-vous, précautions : apprendre de l’expérience des autres.', 'lightbulb', 3),
  ('famille-parentalite', 'Famille et parentalité',
   'Présenter son projet à sa famille, fonder un foyer, accueillir des enfants.', 'family', 4),
  ('developpement-personnel', 'Éducation et développement personnel',
   'Études, travail, projets : grandir pour soi et pour le couple.', 'school', 5),
  ('evenements-locaux', 'Événements et activités locales',
   'Ateliers, conférences et rencontres encadrées près de chez vous.', 'event', 6),
  ('questions-reponses', 'Questions et réponses',
   'Une question sur ZAYA, la sécurité ou la vie à deux ? Posez-la ici.', 'help', 7),
  ('langues-regions', 'Communautés linguistiques et régionales',
   'Échanger dans sa langue et autour de sa région.', 'translate', 8)
on conflict (slug) do nothing;
$m0088$;
    raise notice '0088_community_bootstrap : appliquée';
  end if;
end $zaya$;

commit;
