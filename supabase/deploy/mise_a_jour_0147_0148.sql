-- ZAYA — MISE À JOUR : swipes Premium illimités et refus de connexion des comptes bannis ou supprimés.
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.my_swipe_quota()') is null or to_regprocedure('public.pin_login_check(text,text,text)') is null then raise exception 'Les migrations 0016 (swipes) et 0071 (connexion par code) doivent d''abord être appliquées.'; end if;
end $zaya$;

-- ═════════════════════════════ 0147_premium_unlimited_swipes.sql
do $zaya$
begin
  if position('unlimited' in lower(pg_get_functiondef('public.my_swipe_quota()'::regprocedure))) > 0 then
    raise notice '0147_premium_unlimited_swipes : déjà présente, ignorée';
  else
    execute $m0147$
-- Les membres Premium ne sont soumis à aucun plafond de swipes.
-- Les événements restent journalisés pour l'historique et la prévention des abus.
create or replace function public.my_swipe_quota() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_start timestamptz;
  v_limit int;
  v_used int := 0;
  v_unlimited boolean;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  v_unlimited := public.is_premium(v_me);
  v_start := public.swipe_period_start(v_me);
  if v_unlimited then
    return jsonb_build_object(
      'enabled', true, 'unlimited', true, 'limit', null, 'used', 0,
      'remaining', null, 'extra', 0, 'window_hours', public.cfg_int('swipe_window_hours', 8),
      'resets_at', null
    );
  end if;
  v_limit := public.cfg_int('swipe_quota_free', 50);
  if v_start is not null then
    select count(*) into v_used from public.swipe_events
    where user_id = v_me and not extra and created_at >= v_start;
  end if;
  return jsonb_build_object(
    'enabled', public.cfg_bool('swipe_quota_enabled', true), 'unlimited', false,
    'limit', v_limit, 'used', v_used, 'remaining', greatest(v_limit - v_used, 0),
    'extra', greatest(public.swipe_extra_balance(v_me), 0),
    'window_hours', public.cfg_int('swipe_window_hours', 8),
    'resets_at', case when v_start is null then null
      else v_start + make_interval(hours => public.cfg_int('swipe_window_hours', 8)) end
  );
end;
$$;

create or replace function public.consume_swipe(p_user uuid, p_target uuid, p_action text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_start timestamptz;
  v_used int;
  v_limit int;
  v_window interval := make_interval(hours => public.cfg_int('swipe_window_hours', 8));
begin
  perform pg_advisory_xact_lock(hashtext('swipe:' || p_user::text));
  if public.is_premium(p_user) then
    insert into public.swipe_events (user_id, target_id, action) values (p_user, p_target, p_action);
    return jsonb_build_object('ok', true, 'unlimited', true);
  end if;
  if not public.cfg_bool('swipe_quota_enabled', true) then
    insert into public.swipe_events (user_id, target_id, action) values (p_user, p_target, p_action);
    return jsonb_build_object('ok', true);
  end if;
  v_start := public.swipe_period_start(p_user);
  if v_start is null then
    v_start := now();
    insert into public.swipe_periods (user_id, started_at) values (p_user, v_start)
      on conflict (user_id) do update set started_at = excluded.started_at;
  end if;
  v_limit := public.cfg_int('swipe_quota_free', 50);
  select count(*) into v_used from public.swipe_events
  where user_id = p_user and not extra and created_at >= v_start;
  if v_used < v_limit then
    insert into public.swipe_events (user_id, target_id, action) values (p_user, p_target, p_action);
  elsif public.swipe_extra_balance(p_user) > 0 then
    insert into public.swipe_events (user_id, target_id, action, extra) values (p_user, p_target, p_action, true);
  else
    return jsonb_build_object('ok', false, 'limit', v_limit, 'resets_at', v_start + v_window);
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

revoke execute on function public.my_swipe_quota() from public, anon;
grant execute on function public.my_swipe_quota() to authenticated;
revoke execute on function public.consume_swipe(uuid, uuid, text) from public, anon, authenticated;
$m0147$;
    raise notice '0147_premium_unlimited_swipes : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0148_block_inactive_pin_login.sql
do $zaya$
begin
  if position('account_unavailable' in pg_get_functiondef('public.pin_login_check(text,text,text)'::regprocedure)) > 0 then
    raise notice '0148_block_inactive_pin_login : déjà présente, ignorée';
  else
    execute $m0148$
-- Les comptes supprimés, suspendus ou bannis ne peuvent plus ouvrir une session par PIN.
create or replace function public.pin_login_check(p_phone text, p_pin text, p_ip text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_phone text := public.normalize_phone(p_phone);
  v_user uuid;
  v_status public.profile_status;
  r private.member_pins;
  v_max int := public.cfg_int('pin_max_attempts', 5);
begin
  if not public.cfg_bool('pin_login_enabled', false) then
    return jsonb_build_object('status', 'disabled');
  end if;
  if private.rate_exceeded('attempt:' || private.ip_key(p_ip), public.cfg_int('pin_attempts_per_ip', 30), interval '1 hour') then
    return jsonb_build_object('status', 'rate_limited');
  end if;
  select id into v_user from auth.users where phone = v_phone;
  if v_user is null then return jsonb_build_object('status', 'unknown'); end if;

  select p.status into v_status from public.profiles p where p.id = v_user;
  if v_status in ('suspended', 'banned', 'deleted') then
    return jsonb_build_object('status', 'account_unavailable');
  end if;

  select * into r from private.member_pins where user_id = v_user for update;
  if not found then return jsonb_build_object('status', 'no_pin'); end if;
  if r.locked_until is not null and r.locked_until > now() then
    return jsonb_build_object('status', 'locked', 'until', r.locked_until);
  end if;
  if not private.pin_valid_format(p_pin) or private.pin_digest(p_pin, r.salt) <> r.pin_hash then
    if r.failed_attempts + 1 >= v_max then
      update private.member_pins
        set failed_attempts = 0, locked_until = now() + make_interval(mins => public.cfg_int('pin_lock_minutes', 15))
        where user_id = v_user;
      perform public.write_audit('pin_locked', 'auth.users', v_user::text, null, null, 'Trop d''erreurs de code');
      return jsonb_build_object('status', 'locked',
        'until', now() + make_interval(mins => public.cfg_int('pin_lock_minutes', 15)));
    end if;
    update private.member_pins set failed_attempts = failed_attempts + 1 where user_id = v_user;
    return jsonb_build_object('status', 'wrong', 'remaining', v_max - r.failed_attempts - 1);
  end if;
  update private.member_pins set failed_attempts = 0, locked_until = null where user_id = v_user;
  return jsonb_build_object('status', 'ok', 'user_id', v_user, 'phone', v_phone, 'must_change', r.must_change);
end;
$$;
revoke execute on function public.pin_login_check(text, text, text) from public, anon, authenticated;
$m0148$;
    raise notice '0148_block_inactive_pin_login : appliquée';
  end if;
end $zaya$;

commit;
