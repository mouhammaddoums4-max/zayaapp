-- ZAYA — MISE À JOUR : migrations 0088 à 0090 (espaces Communauté, validation des photos, annonces Événements et Mariage).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.communities') is null then raise exception 'La mise à jour 0006 (Communauté) doit d''abord être appliquée.'; end if;
  if to_regprocedure('public.admin_moderate_photo(uuid,moderation_status,text)') is null then raise exception 'La mise à jour 0032 (modération des photos) doit d''abord être appliquée.'; end if;
  if to_regclass('public.ad_campaigns') is null then raise exception 'La mise à jour 0015 (régie publicitaire) doit d''abord être appliquée.'; end if;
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

-- ═════════════════════════════ 0089_photos_validation_admin.sql
do $zaya$
begin
  if exists (select 1 from pg_trigger where tgname = 'photos_zz_require_admin_review_trg')
    and to_regprocedure('public.admin_pending_profile_photos(integer)') is not null
    and exists (select 1 from public.app_config where key = 'photo_auto_publish' and value = 'false'::jsonb) then
    raise notice '0089_photos_validation_admin : déjà présente, ignorée';
  else
    execute $m0089$
-- Toutes les photos de profil doivent être validées par la modération avant d'être visibles.
-- Les changements de statut restent réservés à admin_moderate_photo(), qui journalise la décision.

insert into public.app_config (key, value, description, is_public)
values ('photo_auto_publish', 'false'::jsonb,
        'Les photos de profil restent invisibles jusqu’à leur validation par un modérateur', false)
on conflict (key) do update set
  value = excluded.value,
  description = excluded.description,
  is_public = excluded.is_public;

drop trigger if exists photos_zz_auto_publish_trg on public.profile_photos;

create or replace function public.photos_require_admin_review() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('zaya.internal', true), '0') = '1' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.moderation := 'pending';
    return new;
  end if;

  if new.moderation is distinct from old.moderation then
    raise exception 'PHOTO_MODERATION_ADMIN_REQUIRED';
  end if;
  return new;
end;
$$;

drop trigger if exists photos_zz_require_admin_review_trg on public.profile_photos;
create trigger photos_zz_require_admin_review_trg
  before insert or update of moderation on public.profile_photos
  for each row execute function public.photos_require_admin_review();

revoke execute on function public.photos_require_admin_review() from public, anon, authenticated;

create or replace function public.photo_is_viewable(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profile_photos ph
    where ph.storage_path = p_path
      and (
        (ph.moderation = 'pending'
          and public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]))
        or public.photo_access(ph, auth.uid()) = 'original'
      )
  );
$$;

create function public.can_moderate_profile_photos() returns boolean
language sql stable security definer set search_path = public as $$
  select public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]);
$$;

create function public.admin_pending_profile_photos(p_limit int default 100)
returns table (photo_id uuid, user_id uuid, display_name text, storage_path text, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  return query
    select ph.id, ph.user_id, p.display_name, ph.storage_path, ph.created_at
    from public.profile_photos ph
    join public.profiles p on p.id = ph.user_id
    where ph.moderation = 'pending'
    order by ph.created_at asc
    limit greatest(1, least(coalesce(p_limit, 100), 200));
end;
$$;

revoke execute on function public.can_moderate_profile_photos() from public, anon;
revoke execute on function public.admin_pending_profile_photos(int) from public, anon;
grant execute on function public.can_moderate_profile_photos() to authenticated;
grant execute on function public.admin_pending_profile_photos(int) to authenticated;

-- Les images précédemment auto-publiées repassent en attente pour un contrôle initial par l'équipe.
-- Les fichiers ne sont pas supprimés ; admin_moderate_photo() rétablit la visibilité après revue.
select set_config('zaya.internal', '1', true);
update public.profile_photos set moderation = 'pending' where moderation = 'approved';
select set_config('zaya.internal', '0', true);
$m0089$;
    raise notice '0089_photos_validation_admin : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0090_publicites_evenements_mariage.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'ads_event_every')
    and exists (select 1 from pg_constraint where conname = 'ad_campaigns_placements_check') then
    raise notice '0090_publicites_evenements_mariage : déjà présente, ignorée';
  else
    execute $m0090$
-- Emplacements publicitaires autorisés pour Événements et pour le fil Mariage.
-- Les campagnes restent pilotées par l'administration et peuvent être désactivées dans app_config.

insert into public.app_config (key, value, description, is_public) values
  ('ads_event_every', '6'::jsonb, 'Carte sponsorisée toutes les N cartes dans Événements', true),
  ('ads_marriage_every_passed', '10'::jsonb, 'Annonce après N profils passés dans Mariage', true)
on conflict (key) do nothing;

insert into public.app_config (key, value, description, is_public)
values ('ads_banner_placements', '["explore", "community", "profile", "events", "marriage"]'::jsonb,
        'Écrans où une bannière Google peut apparaître (jamais dans les conversations)', true)
on conflict (key) do update set value = (
  select coalesce(jsonb_agg(distinct placement), '[]'::jsonb)
  from jsonb_array_elements_text(
    coalesce(app_config.value, '[]'::jsonb) || '["events", "marriage"]'::jsonb
  ) as configured(placement)
);

alter table public.ad_campaigns drop constraint if exists ad_campaigns_placements_check;
alter table public.ad_campaigns add constraint ad_campaigns_placements_check
  check (placements <@ array['community_feed', 'explore', 'profile', 'event_feed', 'marriage_feed']::text[]);

create or replace function public.my_ad_settings() returns jsonb
language sql stable security definer set search_path = public as $$
  with me as (
    select auth.uid() as id,
           (not public.is_premium(auth.uid()) or public.cfg_bool('ads_show_to_premium', true)) as allowed
  )
  select case when me.id is null then jsonb_build_object('direct', false, 'admob', false) else jsonb_build_object(
    'direct', me.allowed and public.cfg_bool('ads_direct_enabled', false),
    'admob', me.allowed and public.cfg_bool('ads_admob_enabled', false),
    'non_personalized', public.cfg_bool('ads_admob_non_personalized', true),
    'community_every', greatest(public.cfg_int('ads_community_every', 6), 2),
    'explore_every', greatest(public.cfg_int('ads_explore_every', 8), 2),
    'event_every', greatest(public.cfg_int('ads_event_every', 6), 2),
    'marriage_every_passed', greatest(public.cfg_int('ads_marriage_every_passed', 10), 2),
    'banner_placements', coalesce((select value from public.app_config where key = 'ads_banner_placements'), '[]'::jsonb),
    'banner_unit_android', coalesce((select value #>> '{}' from public.app_config where key = 'admob_banner_unit_android'), ''),
    'interstitial_unit_android',
      coalesce((select value #>> '{}' from public.app_config where key = 'admob_interstitial_unit_android'), ''),
    'interstitial_every_swipes', greatest(public.cfg_int('ads_interstitial_every_swipes', 0), 0),
    'interstitial_min_minutes', greatest(public.cfg_int('ads_interstitial_min_minutes', 10), 1)) end
  from me;
$$;

revoke execute on function public.my_ad_settings() from public, anon;
grant execute on function public.my_ad_settings() to authenticated;
$m0090$;
    raise notice '0090_publicites_evenements_mariage : appliquée';
  end if;
end $zaya$;

commit;
