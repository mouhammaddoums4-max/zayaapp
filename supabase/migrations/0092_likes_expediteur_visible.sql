-- Keep the received-like counter and Premium list consistent with likes created by the server.
-- Previously an incomplete sender could create a pending interest, while the recipient RPC hid it because
-- the sender was not discoverable. Requiring a discoverable sender prevents those invisible new likes.
create or replace function public.send_like(p_target uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_swipe jsonb;
  v_match uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if v_me = p_target then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from profiles where id = v_me and status = 'active' and account_type = 'candidate') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not is_discoverable(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  if not is_discoverable(p_target) or blocked_between(v_me, p_target) then raise exception 'TARGET_UNAVAILABLE'; end if;
  if exists (select 1 from interests where from_user = v_me and to_user = p_target) then
    return jsonb_build_object('status', 'already_liked');
  end if;

  v_swipe := consume_swipe(v_me, p_target, 'like');
  if not (v_swipe ->> 'ok')::boolean then
    return jsonb_build_object('status', 'quota_reached', 'resets_at', v_swipe -> 'resets_at', 'limit', v_swipe -> 'limit');
  end if;

  insert into interests (from_user, to_user) values (v_me, p_target);
  delete from passes where from_user = v_me and to_user = p_target;

  if exists (select 1 from interests where from_user = p_target and to_user = v_me and status = 'pending') then
    update interests set status = 'accepted', responded_at = now()
      where (from_user = v_me and to_user = p_target) or (from_user = p_target and to_user = v_me);
    insert into matches (user_a, user_b) values (least(v_me, p_target), greatest(v_me, p_target))
      on conflict (user_a, user_b) do update set ended_at = null, ended_by = null
      returning id into v_match;
    return jsonb_build_object('status', 'matched', 'match_id', v_match);
  end if;
  return jsonb_build_object('status', 'liked', 'remaining', (my_swipe_quota() ->> 'remaining')::int);
end;
$$;
