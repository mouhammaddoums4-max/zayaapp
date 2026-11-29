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
