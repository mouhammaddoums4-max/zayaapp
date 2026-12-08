-- Une ouverture de fiche est une visite distincte, même si elle vient du même membre dans les 15 minutes.
create or replace function public.record_profile_view(p_target uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or p_target is null or auth.uid() = p_target
     or public.blocked_between(auth.uid(), p_target) then
    return;
  end if;
  insert into public.profile_views (viewer, viewed, discreet)
    select auth.uid(), p_target, p.discreet_browsing
    from public.profiles p where p.id = auth.uid();
end;
$$;
revoke execute on function public.record_profile_view(uuid) from public, anon;
grant execute on function public.record_profile_view(uuid) to authenticated;

-- Preserve l'identité des visites discrètes : seules les visites visibles produisent un signal.
create or replace function public.signals_after_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  case tg_table_name
    when 'interests' then perform public.signal_member_event(new.to_user, 'like', null, null);
    when 'matches' then
      perform public.signal_member_event(new.user_a, 'match', new.user_b, new.id);
      perform public.signal_member_event(new.user_b, 'match', new.user_a, new.id);
    when 'messages' then
      perform public.signal_member_event(
        (select case when m.user_a = new.sender_id then m.user_b else m.user_a end from public.matches m where m.id = new.match_id),
        'message', new.sender_id, new.match_id);
    when 'profile_photos' then perform public.signal_member(coalesce(new.user_id, old.user_id), 'photo');
    when 'premium_grants' then perform public.signal_member(new.user_id, 'premium');
    when 'profiles' then perform public.signal_member(new.id, 'profile');
    when 'profile_views' then
      if not new.discreet then perform public.signal_member_event(new.viewed, 'visit', new.viewer, null); end if;
  end case;
  return null;
end;
$$;
revoke execute on function public.signals_after_change() from public, anon, authenticated;

-- Les visites restent groupées dans l'UI uniquement si elles sont anciennes/lues ; une visite non lue crée
-- toujours sa propre notification et donc son propre signal push.
create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call', 'birthday')
     or not exists (select 1 from public.profiles where id = new.user_id) then
    return null;
  end if;
  if new.kind <> 'visit' then
    update public.member_notifications set count = count + 1, updated_at = now()
    where id = (
      select n.id from public.member_notifications n
      where n.user_id = new.user_id and n.kind = new.kind and n.read_at is null
        and n.actor_id is not distinct from new.actor_id
        and n.entity_id is not distinct from new.entity_id
        and n.updated_at > now() - make_interval(hours => public.cfg_int('notifications_group_hours', 12))
      order by n.updated_at desc limit 1
    );
  end if;
  if new.kind = 'visit' or not found then
    insert into public.member_notifications (user_id, kind, actor_id, entity_id)
      values (new.user_id, new.kind, new.actor_id, new.entity_id);
  end if;
  delete from public.member_notifications
  where user_id = new.user_id
    and updated_at < now() - make_interval(days => public.cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;
