-- Les profils actifs peuvent être découverts sans badge « Profil vérifié ».
-- Une photo minimum est publiée immédiatement et reste soumise à la modération après publication.

insert into public.app_config (key, value, description, is_public)
values
  ('min_profile_photos', '1'::jsonb, 'Nombre minimum de photos pour apparaître dans la découverte', true),
  ('active_languages', '["fr","en"]'::jsonb, 'Langues de l’interface disponibles', true),
  ('photo_auto_publish', 'true'::jsonb, 'Photos visibles dès l''envoi puis modérées après publication', false)
on conflict (key) do update set
  value = excluded.value,
  description = excluded.description,
  is_public = excluded.is_public;

create or replace function public.is_discoverable(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profiles p
    where p.id = p_user and p.account_type = 'candidate' and p.status = 'active'
      and public.approved_photo_count(p.id) >= public.cfg_int('min_profile_photos', 1)
  );
$$;

-- La découverte est ouverte sans badge, mais les actions restent réservées aux profils vérifiés.
create or replace function public.is_discoverable_action_member(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_discoverable(p_user) and exists (
    select 1 from public.profiles p
    where p.id = p_user and p.verification_status = 'approved'
  );
$$;

revoke execute on function public.is_discoverable_action_member(uuid) from public, anon, authenticated;

create or replace function public.require_discoverable_action_member() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_member uuid := nullif(to_jsonb(new) ->> tg_argv[0], '')::uuid;
  v_is_staff boolean := public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]);
  v_is_chat_media boolean := tg_table_name = 'messages' and to_jsonb(new) ->> 'message_kind' = 'media';
begin
  if v_member is null then raise exception 'ACTION_MEMBER_REQUIRED'; end if;
  if auth.uid() is not null and v_member <> auth.uid() and not v_is_staff then
    raise exception 'ACTION_OWNER_MISMATCH';
  end if;
  if auth.uid() = v_member and not v_is_staff and not v_is_chat_media
     and not public.is_discoverable_action_member(v_member) then
    raise exception 'PROFILE_NOT_READY';
  end if;
  return new;
end;
$$;

create or replace function public.received_interests_count() returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.interests i
  where i.to_user = auth.uid() and i.status = 'pending'
    and public.is_discoverable_action_member(i.from_user)
    and not public.blocked_between(i.from_user, i.to_user);
$$;

create or replace function public.received_interests()
returns table (interest_id uuid, user_id uuid, display_name text, age int, city text, photo_path text, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_premium(auth.uid()) then raise exception 'PREMIUM_REQUIRED'; end if;
  return query
    select i.id, p.id, p.display_name, public.age_of(p.birth_date), ci.name,
           (select ph.storage_path from public.profile_photos ph
             where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
             order by ph.position limit 1),
           i.created_at
    from public.interests i
    join public.profiles p on p.id = i.from_user
    left join public.cities ci on ci.id = p.city_id
    where i.to_user = auth.uid() and i.status = 'pending'
      and public.is_discoverable_action_member(p.id)
      and not public.blocked_between(i.from_user, i.to_user)
    order by i.created_at desc;
end;
$$;

create or replace function public.rewind_last_pass() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_depth int;
  v_target uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_discoverable_action_member(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  v_depth := case when public.is_premium(v_me) then public.cfg_int('rewind_depth_premium', 10)
                  else public.cfg_int('rewind_depth_free', 1) end;
  select r.target_id into v_target
  from (select e.target_id, e.created_at from public.swipe_events e
        where e.user_id = v_me and e.action = 'pass'
        order by e.created_at desc, e.id desc limit greatest(v_depth, 0)) r
  where exists (select 1 from public.passes x where x.from_user = v_me and x.to_user = r.target_id)
    and public.is_discoverable(r.target_id) and not public.blocked_between(v_me, r.target_id)
  order by r.created_at desc limit 1;
  if v_target is null then return jsonb_build_object('status', 'nothing'); end if;

  delete from public.passes where from_user = v_me and to_user = v_target;
  return (
    select jsonb_build_object(
      'status', 'rewound', 'id', c.id, 'display_name', c.display_name,
      'age', public.age_of(c.birth_date), 'city', ci.name, 'country_code', c.country_code,
      'bio', c.bio, 'marriage_horizon', c.marriage_horizon,
      'profession', coalesce(pr.label_fr, c.profession_other),
      'languages', to_jsonb(c.languages), 'interests', to_jsonb(c.interests),
      'is_verified', c.verification_status = 'approved', 'is_premium', public.is_premium(c.id),
      'photo_path', (select ph.storage_path from public.profile_photos ph
                     where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
                     order by ph.position limit 1))
    from public.profiles c
    left join public.cities ci on ci.id = c.city_id
    left join public.professions pr on pr.id = c.profession_id
    where c.id = v_target);
end;
$$;

create or replace function public.djomy_create_boost_order(p_user uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_price bigint;
  v_minutes int := public.djomy_config_int('boost_duration_minutes', 60, 10, 1440);
  v_reference text;
  v_tx uuid;
  v_max_pending int := public.djomy_config_int('event_payment_max_pending_per_user', 3, 1, 10);
  v_max_hour int := public.djomy_config_int('event_payment_max_orders_per_hour', 10, 1, 50);
begin
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'boost_payments_enabled'), false) is not true
     or coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'boost_offer_enabled'), false) is not true then
    raise exception 'BOOST_PAYMENT_NOT_CONFIGURED';
  end if;
  if p_user is null or not public.is_discoverable_action_member(p_user) then
    raise exception 'PROFILE_NOT_READY';
  end if;
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::bigint end into v_price
    from public.app_config where key = 'boost_offer_price_gnf';
  if v_price is null or v_price <= 0 then raise exception 'BOOST_NOT_AVAILABLE'; end if;

  perform pg_advisory_xact_lock(hashtextextended('djomy_premium:' || p_user::text, 0));
  perform public.djomy_expire_stale_premium_orders(p_user);
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'boost' and provider = 'djomy_sandbox'
         and created_at > now() - interval '1 hour') >= v_max_hour then
    raise exception 'EVENT_PAYMENT_RATE_LIMITED';
  end if;
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'boost' and provider = 'djomy_sandbox' and status = 'pending') >= v_max_pending then
    raise exception 'EVENT_PAYMENT_TOO_MANY_PENDING';
  end if;

  v_reference := 'ZB-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));
  insert into public.transactions(reference, user_id, service, order_ref, amount, currency, method, provider, status,
                                  idempotency_key)
  values (v_reference, p_user, 'boost', 'boost:' || v_minutes, v_price, 'GNF', 'djomy_gateway', 'djomy_sandbox', 'pending',
          gen_random_uuid()::text)
  returning id into v_tx;
  insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
    values (v_tx, null, 'pending', 'djomy_sandbox', p_user);

  return jsonb_build_object(
    'reference', v_reference,
    'duration_minutes', v_minutes,
    'total_gnf', v_price,
    'currency', 'GNF',
    'expires_at', now() + make_interval(mins => public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240))
  );
end;
$$;

create or replace function public.my_daily_match() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_day date := (now() at time zone 'utc')::date;
  v_cand uuid;
  v_row record;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.feature_enabled('match_of_day') then return jsonb_build_object('status', 'disabled'); end if;
  if not exists (select 1 from public.profiles where id = v_me and status = 'active' and account_type = 'candidate') then
    return jsonb_build_object('status', 'none');
  end if;

  select candidate_id into v_cand from public.daily_matches where user_id = v_me and day = v_day;
  if v_cand is not null then
    if exists (select 1 from public.interests where from_user = v_me and to_user = v_cand)
       or exists (select 1 from public.passes where from_user = v_me and to_user = v_cand)
       or exists (select 1 from public.matches where user_a = least(v_me, v_cand) and user_b = greatest(v_me, v_cand)) then
      return jsonb_build_object('status', 'done');
    end if;
    if public.blocked_between(v_me, v_cand) or not public.is_discoverable_action_member(v_cand) then
      return jsonb_build_object('status', 'none');
    end if;
  else
    select f.id into v_cand
    from public.discovery_feed(50) f
    join public.profiles c on c.id = f.id
    join public.profiles m on m.id = v_me
    where public.is_discoverable_action_member(f.id)
      and public.trust_score(f.id) >= public.cfg_int('trust_min_for_recommendations', 30)
    order by (select count(*) from unnest(f.interests) i where i = any (m.interests)) * 2
             + case when f.marriage_horizon is not distinct from m.marriage_horizon then 3 else 0 end
             + public.trust_score(f.id) / 20 desc, f.id
    limit 1;
    if v_cand is null then return jsonb_build_object('status', 'none'); end if;
    insert into public.daily_matches (user_id, day, candidate_id) values (v_me, v_day, v_cand)
      on conflict (user_id, day) do nothing;
    select candidate_id into v_cand from public.daily_matches where user_id = v_me and day = v_day;
  end if;

  select c.id, c.display_name, public.age_of(c.birth_date) as age, ci.name as city, c.bio,
         (select ph.storage_path from public.profile_photos ph
           where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
           order by ph.position limit 1) as photo_path,
         (select count(*)::int from unnest(c.interests) i where i = any (m.interests)) as shared
    into v_row
  from public.profiles c join public.profiles m on m.id = v_me
  left join public.cities ci on ci.id = c.city_id
  where c.id = v_cand;
  return jsonb_build_object('status', 'ready', 'profile', jsonb_build_object(
    'id', v_row.id, 'display_name', v_row.display_name, 'age', v_row.age, 'city', v_row.city,
    'bio', v_row.bio, 'photo_path', v_row.photo_path, 'shared_interests', v_row.shared, 'is_verified', true));
end;
$$;

create or replace function public.pulse_feed() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_country text;
  v_items jsonb;
  v_stats jsonb;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.feature_enabled('pulse') then return jsonb_build_object('status', 'disabled'); end if;
  select country_code into v_country from public.profiles where id = v_me and status = 'active';
  if not found then return jsonb_build_object('status', 'none'); end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'kind', 'new_member', 'user_id', p.id, 'display_name', p.display_name, 'age', public.age_of(p.birth_date),
           'city', ci.name, 'joined_at', p.created_at,
           'photo_path', (select ph.storage_path from public.profile_photos ph
                           where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
                           order by ph.position limit 1)) order by p.created_at desc), '[]'::jsonb)
    into v_items
  from (
    select p.* from public.profiles p
    join public.pulse_settings s on s.user_id = p.id and s.opted_in
    where p.id <> v_me and p.country_code = v_country and not p.incognito
      and p.created_at > now() - make_interval(days => public.cfg_int('pulse_new_member_days', 14))
      and public.is_discoverable_action_member(p.id) and not public.blocked_between(v_me, p.id)
      and public.trust_score(p.id) >= public.cfg_int('trust_min_for_recommendations', 30)
    order by p.created_at desc limit 20
  ) p
  left join public.cities ci on ci.id = p.city_id;

  select coalesce(jsonb_agg(jsonb_build_object('city', g.city, 'members', g.n, 'active_this_week', g.active)), '[]'::jsonb)
    into v_stats
  from (
    select ci.name as city, count(*)::int as n,
           count(*) filter (where p.last_active_at > now() - interval '7 days')::int as active
    from public.profiles p join public.cities ci on ci.id = p.city_id
    where p.country_code = v_country and p.status = 'active' and p.account_type = 'candidate'
    group by ci.name
    having count(*) >= public.cfg_int('pulse_min_group', 20)
  ) g;

  return jsonb_build_object(
    'status', 'ready',
    'opted_in', coalesce((select opted_in from public.pulse_settings where user_id = v_me), false),
    'items', v_items, 'stats', v_stats
  );
end;
$$;

create or replace function public.spend_credits(p_use text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_cost int := public.djomy_config_int('credit_cost_boost', 1, 1, 100);
  v_minutes int := public.djomy_config_int('boost_duration_minutes', 60, 10, 1440);
  v_start timestamptz;
  v_end timestamptz;
  v_boost uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_use is distinct from 'boost' then raise exception 'CREDIT_USE_UNKNOWN'; end if;
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'boost_offer_enabled'), false) is not true then
    raise exception 'BOOST_NOT_AVAILABLE';
  end if;
  if not public.is_discoverable_action_member(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  perform pg_advisory_xact_lock(hashtextextended('credits:' || v_me::text, 0));
  if public.credit_balance(v_me) < v_cost then raise exception 'CREDIT_INSUFFICIENT'; end if;

  v_start := greatest(now(), coalesce((select max(b.ends_at) from public.profile_boosts b
                                        where b.user_id = v_me and b.status = 'active' and b.ends_at > now()), now()));
  v_end := v_start + make_interval(mins => v_minutes);
  insert into public.profile_boosts(user_id, transaction_id, starts_at, ends_at, source)
    values (v_me, null, v_start, v_end, 'credits') returning id into v_boost;
  insert into public.credit_ledger(user_id, delta, reason, boost_id) values (v_me, -v_cost, 'spend_boost', v_boost);
  return jsonb_build_object('use', 'boost', 'boost_ends_at', v_end, 'balance', public.credit_balance(v_me));
end;
$$;

create or replace function public.discovery_feed(p_limit int default 20)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text,
  marriage_horizon public.marriage_horizon, profession text, languages text[], interests text[],
  is_verified boolean, is_premium boolean, photo_path text
)
language sql stable security definer set search_path = public as $$
  with me as (
    select p.*, s.confession as my_confession, public.age_of(p.birth_date) as my_age,
           public.is_premium(p.id) as my_premium
    from public.profiles p
    left join public.profile_sensitive s on s.user_id = p.id
    where p.id = auth.uid() and p.status = 'active' and p.account_type = 'candidate'
  )
  select c.id, c.display_name, public.age_of(c.birth_date), ci.name, c.country_code, c.bio,
         c.marriage_horizon, coalesce(pr.label_fr, c.profession_other), c.languages, c.interests,
         c.verification_status = 'approved', public.is_premium(c.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position limit 1)
  from me
  join public.profiles c on c.id <> me.id
  left join public.discovery_preferences mp on mp.user_id = me.id
  left join public.discovery_preferences cp on cp.user_id = c.id
  left join public.profile_sensitive cs on cs.user_id = c.id
  left join public.cities ci on ci.id = c.city_id
  left join public.professions pr on pr.id = c.profession_id
  where public.is_discoverable(c.id)
    and c.gender = me.seeking_gender and c.seeking_gender = me.gender
    and public.age_of(c.birth_date) between coalesce(mp.age_min, 18) and coalesce(mp.age_max, 99)
    and me.my_age between coalesce(cp.age_min, 18) and coalesce(cp.age_max, 99)
    and c.country_code = any (coalesce(mp.country_codes, array[me.country_code]))
    and me.country_code = any (coalesce(cp.country_codes, array[c.country_code]))
    and public.confession_ok(mp.confession_mode, mp.confessions, me.my_confession, cs.confession)
    and public.confession_ok(cp.confession_mode, cp.confessions, cs.confession, me.my_confession)
    and (coalesce(cardinality(mp.city_ids), 0) = 0 or c.city_id = any (mp.city_ids))
    and (not me.my_premium or (
          (coalesce(cardinality(mp.languages), 0) = 0 or c.languages && mp.languages)
      and (coalesce(cardinality(mp.marriage_horizons), 0) = 0 or c.marriage_horizon = any (mp.marriage_horizons))
      and (coalesce(cardinality(mp.marital_statuses), 0) = 0 or c.marital_status = any (mp.marital_statuses))
      and (coalesce(cardinality(mp.education_keys), 0) = 0 or c.education_key = any (mp.education_keys))
      and (mp.children_max is null or c.children_count <= mp.children_max)
    ))
    and not public.blocked_between(me.id, c.id)
    and not exists (select 1 from public.interests i where i.from_user = me.id and i.to_user = c.id)
    and not exists (select 1 from public.passes x where x.from_user = me.id and x.to_user = c.id)
    and not exists (
      select 1 from public.matches m
      where m.user_a = least(me.id, c.id) and m.user_b = greatest(me.id, c.id)
    )
    and (not c.incognito or exists (
      select 1 from public.interests i where i.from_user = c.id and i.to_user = me.id
    ))
  order by public.is_boosted(c.id) desc, c.last_active_at desc
  limit least(greatest(p_limit, 1), 50);
$$;

create or replace function public.photos_require_admin_review() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('zaya.internal', true), '0') = '1' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.moderation := case
      when public.cfg_bool('photo_auto_publish', true) then 'approved'::public.moderation_status
      else 'pending'::public.moderation_status
    end;
    return new;
  end if;

  if new.moderation is distinct from old.moderation then
    raise exception 'PHOTO_MODERATION_ADMIN_REQUIRED';
  end if;
  return new;
end;
$$;

select set_config('zaya.internal', '1', true);
update public.profile_photos set moderation = 'approved' where moderation = 'pending';
select set_config('zaya.internal', '0', true);
