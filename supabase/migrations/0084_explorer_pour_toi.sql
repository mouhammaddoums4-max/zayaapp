-- Activités privées de l'onglet Explorer > Pour toi et repérage des nouveaux membres.
-- Les profils retournés restent limités à ceux qui sont visibles par le membre appelant.

insert into public.app_config (key, value, description, is_public)
values ('new_member_badge_days', '7'::jsonb, 'Nombre de jours pendant lesquels un nouveau profil porte la mention « vient de s’inscrire »', true)
on conflict (key) do nothing;

create index if not exists profile_views_viewer_recent_idx
  on public.profile_views (viewer, viewed_at desc);

create function public.my_viewed_profiles(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  with latest as (
    select distinct on (v.viewed) v.viewed, v.viewed_at
    from public.profile_views v
    where v.viewer = auth.uid() and v.viewed_at >= now() - interval '30 days'
    order by v.viewed, v.viewed_at desc
  )
  select p.id, p.display_name, public.age_of(p.birth_date), c.name, p.country_code, p.bio,
         p.marriage_horizon::text, coalesce(pr.label_fr, p.profession_other), p.languages, p.interests,
         p.verification_status = 'approved', public.is_premium(p.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         p.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
  from latest v
  join public.profiles p on p.id = v.viewed
  left join public.cities c on c.id = p.city_id
  left join public.professions pr on pr.id = p.profession_id
  where public.is_discoverable(p.id) and not public.blocked_between(auth.uid(), p.id)
  order by v.viewed_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

create function public.my_sent_likes_activity(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  select p.id, p.display_name, public.age_of(p.birth_date), c.name, p.country_code, p.bio,
         p.marriage_horizon::text, coalesce(pr.label_fr, p.profession_other), p.languages, p.interests,
         p.verification_status = 'approved', public.is_premium(p.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         p.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
  from public.interests i
  join public.profiles p on p.id = i.to_user
  left join public.cities c on c.id = p.city_id
  left join public.professions pr on pr.id = p.profession_id
  where i.from_user = auth.uid() and i.status in ('pending', 'accepted')
    and not public.blocked_between(i.from_user, i.to_user)
    and ((i.status = 'pending' and public.is_discoverable(p.id))
         or (i.status = 'accepted' and p.status = 'active'))
  order by i.created_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

create function public.my_sent_flowers(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, flower_note text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  select p.id, p.display_name, public.age_of(p.birth_date), c.name, p.country_code, p.bio,
         p.marriage_horizon::text, coalesce(pr.label_fr, p.profession_other), p.languages, p.interests,
         p.verification_status = 'approved', public.is_premium(p.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         i.flower_note,
         p.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
  from public.interests i
  join public.profiles p on p.id = i.to_user
  left join public.cities c on c.id = p.city_id
  left join public.professions pr on pr.id = p.profession_id
  where i.from_user = auth.uid() and i.is_flower and i.status in ('pending', 'accepted')
    and not public.blocked_between(i.from_user, i.to_user)
    and ((i.status = 'pending' and public.is_discoverable(p.id))
         or (i.status = 'accepted' and p.status = 'active'))
  order by i.flower_at desc nulls last, i.created_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

create function public.my_new_members(p_limit int default 30)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text, marriage_horizon text,
  profession text, languages text[], interests text[], is_verified boolean, is_premium boolean,
  photo_path text, is_new_member boolean
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;

  return query
  with me as (
    select p.*, s.confession as my_confession, public.age_of(p.birth_date) as my_age
    from public.profiles p
    left join public.profile_sensitive s on s.user_id = p.id
    where p.id = auth.uid() and p.status = 'active' and p.account_type = 'candidate'
  )
  select c.id, c.display_name, public.age_of(c.birth_date), ci.name, c.country_code, c.bio,
         c.marriage_horizon::text, coalesce(pr.label_fr, c.profession_other), c.languages, c.interests,
         c.verification_status = 'approved', public.is_premium(c.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position, ph.created_at, ph.id limit 1),
         true
  from me
  join public.profiles c on c.id <> me.id
  left join public.discovery_preferences mp on mp.user_id = me.id
  left join public.discovery_preferences cp on cp.user_id = c.id
  left join public.profile_sensitive cs on cs.user_id = c.id
  left join public.cities ci on ci.id = c.city_id
  left join public.professions pr on pr.id = c.profession_id
  where public.is_discoverable(c.id)
    and c.created_at >= now() - make_interval(days => greatest(1, least(public.cfg_int('new_member_badge_days', 7), 30)))
    and c.gender = me.seeking_gender and c.seeking_gender = me.gender
    and public.age_of(c.birth_date) between coalesce(mp.age_min, 18) and coalesce(mp.age_max, 99)
    and me.my_age between coalesce(cp.age_min, 18) and coalesce(cp.age_max, 99)
    and c.country_code = any (coalesce(mp.country_codes, array[me.country_code]))
    and me.country_code = any (coalesce(cp.country_codes, array[c.country_code]))
    and public.confession_ok(mp.confession_mode, mp.confessions, me.my_confession, cs.confession)
    and public.confession_ok(cp.confession_mode, cp.confessions, cs.confession, me.my_confession)
    and not public.blocked_between(me.id, c.id)
    and not exists (select 1 from public.interests i where i.from_user = me.id and i.to_user = c.id)
    and not exists (select 1 from public.passes x where x.from_user = me.id and x.to_user = c.id)
    and not exists (select 1 from public.matches m where m.user_a = least(me.id, c.id) and m.user_b = greatest(me.id, c.id))
    and (not c.incognito or exists (select 1 from public.interests i where i.from_user = c.id and i.to_user = me.id))
  order by c.created_at desc
  limit greatest(1, least(coalesce(p_limit, 30), 50));
end;
$$;

revoke execute on function public.my_viewed_profiles(int) from public, anon;
revoke execute on function public.my_sent_likes_activity(int) from public, anon;
revoke execute on function public.my_sent_flowers(int) from public, anon;
revoke execute on function public.my_new_members(int) from public, anon;
grant execute on function public.my_viewed_profiles(int) to authenticated;
grant execute on function public.my_sent_likes_activity(int) to authenticated;
grant execute on function public.my_sent_flowers(int) to authenticated;
grant execute on function public.my_new_members(int) to authenticated;
