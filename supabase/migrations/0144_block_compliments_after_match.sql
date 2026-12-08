-- Un compliment Fleur ne peut plus être envoyé après la création d'un match actif.
create or replace function public.send_flower(p_target uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_note text := btrim(coalesce(p_note, ''));
  v_result jsonb;
  v_category text;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.cfg_bool('flowers_enabled', false) then raise exception 'FEATURE_DISABLED'; end if;
  if not public.is_premium(v_me) then raise exception 'PREMIUM_REQUIRED'; end if;
  if v_me = p_target then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from public.profiles where id = v_me and status = 'active' and account_type = 'candidate') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if exists (
    select 1 from public.matches m
    where m.ended_at is null
      and m.user_a = least(v_me, p_target)
      and m.user_b = greatest(v_me, p_target)
  ) then
    raise exception 'MATCH_ALREADY_EXISTS';
  end if;
  if not public.is_discoverable(p_target) or public.blocked_between(v_me, p_target) then
    raise exception 'TARGET_UNAVAILABLE';
  end if;
  if char_length(v_note) not between 1 and 160 then raise exception 'INVALID_FLOWER_NOTE'; end if;
  if exists (select 1 from public.interests where from_user = v_me and to_user = p_target and is_flower) then
    return jsonb_build_object('status', 'already_sent');
  end if;

  if (
    (select count(*) from public.interests
     where from_user = v_me and is_flower and flower_at >= date_trunc('day', now()))
    + (select count(*) from public.message_violations
       where user_id = v_me and context = 'flower' and created_at >= date_trunc('day', now()))
  ) >= public.cfg_int('flowers_per_day', 3) then
    raise exception 'FLOWER_LIMIT';
  end if;

  v_category := public.message_violation_category(v_note);
  if v_category is null and public.contains_link(v_note) then v_category := 'link'; end if;
  if v_category is null and public.contains_contact_details(v_note) then v_category := 'contact_details'; end if;
  if v_category is null and public.scam_category(v_note) is not null then v_category := 'money_request'; end if;
  if v_category is not null then
    insert into public.message_violations (user_id, category, context) values (v_me, v_category, 'flower');
    return jsonb_build_object('status', 'blocked', 'category', v_category);
  end if;

  v_result := public.send_like(p_target);
  if v_result ->> 'status' not in ('liked', 'matched', 'already_liked') then return v_result; end if;
  update public.interests
     set is_flower = true, flower_at = now(), flower_note = v_note
   where from_user = v_me and to_user = p_target;
  return v_result || jsonb_build_object('flower', true);
end;
$$;
revoke execute on function public.send_flower(uuid, text) from public, anon;
grant execute on function public.send_flower(uuid, text) to authenticated;
