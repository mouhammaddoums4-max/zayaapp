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
