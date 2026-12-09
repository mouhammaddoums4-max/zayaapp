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
