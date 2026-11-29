-- Diagnostic en lecture seule pour les comptes de préproduction 620000001 et 620000002.
-- Supabase > SQL Editor > projet lié > New query. Cette requête ne modifie aucune donnée.
with selected_users as (
  select u.id, right(regexp_replace(coalesce(u.phone, ''), '\D', '', 'g'), 9) as phone_suffix
  from auth.users u
  where right(regexp_replace(coalesce(u.phone, ''), '\D', '', 'g'), 9) in ('620000001', '620000002')
), account_profiles as (
  select su.phone_suffix, p.*, public.age_of(p.birth_date) as current_age,
         public.is_discoverable(p.id) as discoverable,
         (select count(*)::int from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved') as approved_photos
  from selected_users su
  join public.profiles p on p.id = su.id
)
select me.phone_suffix as compte_qui_cherche,
       other.phone_suffix as profil_recherche,
       me.status::text as statut_chercheur,
       me.verification_status::text as verification_chercheur,
       me.approved_photos as photos_approuvees_chercheur,
       me.discoverable as chercheur_visible,
       other.status::text as statut_profil,
       other.verification_status::text as verification_profil,
       other.approved_photos as photos_approuvees_profil,
       other.discoverable as profil_visible,
       me.city_id = other.city_id and me.city_id is not null as meme_commune,
       me.gender = other.seeking_gender and me.seeking_gender = other.gender as genres_compatibles,
       other.current_age between coalesce(mp.age_min, 18) and coalesce(mp.age_max, 99)
         and me.current_age between coalesce(cp.age_min, 18) and coalesce(cp.age_max, 99) as ages_compatibles,
       other.country_code = any(coalesce(mp.country_codes, array[me.country_code]))
         and me.country_code = any(coalesce(cp.country_codes, array[other.country_code])) as pays_compatibles,
       (coalesce(cardinality(mp.city_ids), 0) = 0 or other.city_id = any(mp.city_ids)) as filtre_ville_ok,
       public.confession_ok(mp.confession_mode, mp.confessions, ms.confession, os.confession)
         and public.confession_ok(cp.confession_mode, cp.confessions, os.confession, ms.confession) as filtre_confession_ok,
       (not public.is_premium(me.id) or (
          (coalesce(cardinality(mp.languages), 0) = 0 or other.languages && mp.languages)
          and (coalesce(cardinality(mp.marriage_horizons), 0) = 0 or other.marriage_horizon = any(mp.marriage_horizons))
          and (coalesce(cardinality(mp.marital_statuses), 0) = 0 or other.marital_status = any(mp.marital_statuses))
          and (coalesce(cardinality(mp.education_keys), 0) = 0 or other.education_key = any(mp.education_keys))
          and (mp.children_max is null or other.children_count <= mp.children_max)
       )) as filtres_premium_ok,
       not public.blocked_between(me.id, other.id) as pas_de_blocage,
       not exists (select 1 from public.interests i where i.from_user = me.id and i.to_user = other.id) as pas_de_like_precedent,
       not exists (select 1 from public.passes x where x.from_user = me.id and x.to_user = other.id) as pas_de_pass_precedent,
       not exists (select 1 from public.matches m where m.user_a = least(me.id, other.id) and m.user_b = greatest(me.id, other.id)) as pas_de_match_historique,
       (not other.incognito or exists (select 1 from public.interests i where i.from_user = other.id and i.to_user = me.id)) as incognito_autorise,
       (select count(*)::int from public.interests i where i.to_user = me.id and i.status = 'pending') as likes_recus_en_attente,
       (select count(*)::int from public.interests i
        where i.to_user = me.id and i.status = 'pending' and public.is_discoverable(i.from_user)
          and not public.blocked_between(i.from_user, i.to_user)) as likes_recus_affichables,
       (select count(*)::int from public.interests i where i.to_user = me.id and i.status = 'accepted') as likes_devenus_match
from account_profiles me
join account_profiles other on me.id <> other.id
left join public.discovery_preferences mp on mp.user_id = me.id
left join public.discovery_preferences cp on cp.user_id = other.id
left join public.profile_sensitive ms on ms.user_id = me.id
left join public.profile_sensitive os on os.user_id = other.id
order by compte_qui_cherche;
