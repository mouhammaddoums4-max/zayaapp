-- 0151 : limitation des matchs actifs (demande du propriétaire du 09/12/2026).
-- Gratuit : 5 matchs actifs au plus ; Premium : 10. Quotas configurables par l'administration.
-- Règles :
--   * Un nouveau match ne se forme que si LES DEUX membres sont sous leur quota (vérifié côté serveur).
--   * Un membre au quota ne peut pas obtenir de nouveau match (bloqué à l'instant où il aimerait quelqu'un qui
--     l'a déjà aimé) : l'application affiche l'écran « emplacements occupés ».
--   * Un like non réciproque reste permis même au quota : il n'ouvrira un match que plus tard, quand le membre aura
--     de la place (re-évalué à chaque unmatch).
--   * Unmatch libère une place et reforme, du plus ancien au plus récent, les matchs réciproques en attente.
--   * Jamais de suppression automatique d'un match. Retour Premium → gratuit : les matchs existants sont conservés,
--     les nouveaux sont bloqués tant que le nombre de matchs actifs dépasse le quota gratuit.

insert into public.app_config (key, value, description, is_public) values
  ('match_quota_free', '5'::jsonb, 'Nombre maximum de matchs actifs — compte gratuit', true),
  ('match_quota_premium', '10'::jsonb, 'Nombre maximum de matchs actifs — compte Premium', true)
on conflict (key) do nothing;

create function public.active_match_count(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.matches
   where ended_at is null and (user_a = p_user or user_b = p_user);
$$;

create function public.match_quota_for(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select case when public.is_premium(p_user) then public.cfg_int('match_quota_premium', 10)
              else public.cfg_int('match_quota_free', 5) end;
$$;

create function public.my_match_slots() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  return jsonb_build_object(
    'active', public.active_match_count(v_me),
    'max', public.match_quota_for(v_me),
    'is_premium', public.is_premium(v_me),
    'full', public.active_match_count(v_me) >= public.match_quota_for(v_me));
end;
$$;

-- Forme un match entre deux membres seulement si l'intérêt est réciproque, qu'aucun match (même terminé) n'existe
-- déjà pour la paire (on ne ressuscite jamais un match terminé) et que les DEUX sont sous leur quota.
create function public.try_form_match(p_a uuid, p_b uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_match uuid;
begin
  if p_a is null or p_b is null or p_a = p_b then return null; end if;
  if not exists (select 1 from public.interests where from_user = p_a and to_user = p_b)
     or not exists (select 1 from public.interests where from_user = p_b and to_user = p_a) then
    return null;
  end if;
  if exists (select 1 from public.matches
              where user_a = least(p_a, p_b) and user_b = greatest(p_a, p_b)) then
    return null;
  end if;
  if public.active_match_count(p_a) >= public.match_quota_for(p_a)
     or public.active_match_count(p_b) >= public.match_quota_for(p_b) then
    return null;
  end if;
  update public.interests set status = 'accepted', responded_at = now()
    where (from_user = p_a and to_user = p_b) or (from_user = p_b and to_user = p_a);
  insert into public.matches (user_a, user_b) values (least(p_a, p_b), greatest(p_a, p_b))
    returning id into v_match;
  return v_match;
end;
$$;
revoke execute on function public.try_form_match(uuid, uuid) from public, anon, authenticated;

create or replace function public.send_like(p_target uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_swipe jsonb;
  v_match uuid;
  v_reciprocal boolean;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if v_me = p_target then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from public.profiles where id = v_me and status = 'active' and account_type = 'candidate') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not public.is_discoverable(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  if not public.is_discoverable(p_target) or public.blocked_between(v_me, p_target) then
    raise exception 'TARGET_UNAVAILABLE';
  end if;
  if exists (select 1 from public.interests where from_user = v_me and to_user = p_target) then
    return jsonb_build_object('status', 'already_liked');
  end if;

  v_reciprocal := exists (
    select 1 from public.interests where from_user = p_target and to_user = v_me and status = 'pending');

  -- Quota de matchs : au quota, pas de nouveau match ; l'application montre « emplacements occupés ».
  if v_reciprocal and public.active_match_count(v_me) >= public.match_quota_for(v_me) then
    return jsonb_build_object('status', 'match_quota_reached', 'active', public.active_match_count(v_me),
      'max', public.match_quota_for(v_me), 'is_premium', public.is_premium(v_me));
  end if;

  v_swipe := public.consume_swipe(v_me, p_target, 'like');
  if not (v_swipe ->> 'ok')::boolean then
    return jsonb_build_object('status', 'quota_reached', 'resets_at', v_swipe -> 'resets_at', 'limit', v_swipe -> 'limit');
  end if;

  insert into public.interests (from_user, to_user) values (v_me, p_target);
  delete from public.passes where from_user = v_me and to_user = p_target;

  if v_reciprocal then
    v_match := public.try_form_match(v_me, p_target);
    if v_match is not null then
      return jsonb_build_object('status', 'matched', 'match_id', v_match);
    end if;
    -- L'autre membre est au quota : son like et le mien restent en attente ; le match se formera quand il libérera une place.
    return jsonb_build_object('status', 'liked', 'deferred', true,
      'remaining', (public.my_swipe_quota() ->> 'remaining')::int);
  end if;
  return jsonb_build_object('status', 'liked', 'remaining', (public.my_swipe_quota() ->> 'remaining')::int);
end;
$$;

-- Unmatch : libère une place et reforme les matchs réciproques qui attendaient, du plus ancien au plus récent.
create or replace function public.unmatch(p_match uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_other uuid;
begin
  update public.matches set ended_at = now(), ended_by = v_me
    where id = p_match and ended_at is null and v_me in (user_a, user_b);
  if not found then raise exception 'MATCH_NOT_FOUND'; end if;

  for v_other in
    select case when i.from_user = v_me then i.to_user else i.from_user end as other
    from public.interests i
    where i.from_user = v_me
      and exists (select 1 from public.interests j where j.from_user = i.to_user and j.to_user = v_me)
      and not exists (select 1 from public.matches m
                       where m.user_a = least(v_me, i.to_user) and m.user_b = greatest(v_me, i.to_user))
    order by i.created_at
  loop
    exit when public.active_match_count(v_me) >= public.match_quota_for(v_me);
    perform public.try_form_match(v_me, v_other);
  end loop;
end;
$$;

revoke execute on function public.active_match_count(uuid), public.match_quota_for(uuid) from public, anon, authenticated;
revoke execute on function public.my_match_slots() from public, anon;
grant execute on function public.my_match_slots() to authenticated;
