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
