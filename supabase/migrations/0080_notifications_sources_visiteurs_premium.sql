-- Notifications contextualisées et liste des visiteurs réservée à Premium.
-- Les événements de messagerie ne contiennent jamais le texte du message.

alter table public.member_signals add column if not exists actor_id uuid references public.profiles(id) on delete set null;
alter table public.member_notifications add column if not exists actor_id uuid references public.profiles(id) on delete set null;
alter table public.member_notifications add column if not exists entity_id uuid;

create or replace function public.signal_member_event(p_user uuid, p_kind text, p_actor uuid, p_entity uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_user is null then return; end if;
  delete from member_signals where user_id = p_user and created_at < now() - interval '1 day';
  insert into member_signals (user_id, kind, actor_id, entity_id)
    values (p_user, p_kind, p_actor, p_entity);
end;
$$;
revoke execute on function public.signal_member_event(uuid, text, uuid, uuid) from public, anon, authenticated;

create or replace function public.signals_after_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  case tg_table_name
    when 'interests' then
      -- Les likes restent anonymes dans l'historique des notifications.
      perform signal_member_event(new.to_user, 'like', null, null);
    when 'matches' then
      perform signal_member_event(new.user_a, 'match', new.user_b, new.id);
      perform signal_member_event(new.user_b, 'match', new.user_a, new.id);
    when 'messages' then
      perform signal_member_event(
        (select case when m.user_a = new.sender_id then m.user_b else m.user_a end from matches m where m.id = new.match_id),
        'message', new.sender_id, new.match_id);
    when 'profile_photos' then
      perform signal_member(coalesce(new.user_id, old.user_id), 'photo');
    when 'premium_grants' then
      perform signal_member(new.user_id, 'premium');
    when 'profiles' then
      perform signal_member(new.id, 'profile');
    when 'profile_views' then
      perform signal_member_event(new.viewed, 'visit', new.viewer, null);
  end case;
  return null;
end;
$$;
revoke execute on function public.signals_after_change() from public, anon, authenticated;

create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium')
     or not exists (select 1 from profiles where id = new.user_id) then
    return null;
  end if;
  update member_notifications set count = count + 1, updated_at = now()
  where id = (
    select n.id from member_notifications n
    where n.user_id = new.user_id and n.kind = new.kind and n.read_at is null
      and n.actor_id is not distinct from new.actor_id
      and n.entity_id is not distinct from new.entity_id
      and n.updated_at > now() - make_interval(hours => cfg_int('notifications_group_hours', 12))
    order by n.updated_at desc limit 1
  );
  if not found then
    insert into member_notifications (user_id, kind, actor_id, entity_id)
      values (new.user_id, new.kind, new.actor_id, new.entity_id);
  end if;
  delete from member_notifications
  where user_id = new.user_id and updated_at < now() - make_interval(days => cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;

-- Les identités sont renvoyées seulement quand la relation autorise déjà à les voir : match actif pour un message,
-- et Premium + choix de discrétion respecté pour les visites. Les likes restent sans nom.
create or replace function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id, 'kind', n.kind, 'count', n.count, 'at', n.updated_at, 'read', n.read_at is not null,
           'entity_id', n.entity_id,
           'source_name', case
             when n.kind in ('message', 'match') and exists (
               select 1 from matches m
               where m.id = n.entity_id and m.ended_at is null
                 and auth.uid() in (m.user_a, m.user_b)
                 and n.actor_id in (m.user_a, m.user_b)
                 and not blocked_between(m.user_a, m.user_b)
             ) then (select p.display_name from profiles p where p.id = n.actor_id and p.status = 'active')
             else null end)
         order by n.updated_at desc), '[]'::jsonb)
  from (select * from member_notifications where user_id = auth.uid()
        order by updated_at desc limit greatest(1, least(coalesce(p_limit, 50), 200))) n;
$$;

revoke all on public.member_notifications from anon, authenticated;
grant select on public.member_notifications to authenticated;

create function public.my_profile_visitors(p_limit int default 50)
returns table (id uuid, display_name text, age int, city text, is_verified boolean, is_premium boolean,
               photo_path text, viewed_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_premium(auth.uid()) then raise exception 'PREMIUM_REQUIRED'; end if;
  return query
    select p.id, p.display_name, age_of(p.birth_date), c.name,
           p.verification_status = 'verified', public.is_premium(p.id),
           (select ph.storage_path from profile_photos ph
             where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
             order by ph.position limit 1), latest.viewed_at
    from (
      select distinct on (v.viewer) v.viewer, v.viewed_at
      from profile_views v
      join profiles visitor on visitor.id = v.viewer
      where v.viewed = auth.uid() and not v.discreet and not visitor.discreet_browsing
        and v.viewed_at >= now() - interval '30 days'
        and is_discoverable(v.viewer) and not blocked_between(v.viewer, auth.uid())
      order by v.viewer, v.viewed_at desc
    ) latest
    join profiles p on p.id = latest.viewer
    left join cities c on c.id = p.city_id
    order by latest.viewed_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;
revoke execute on function public.my_profile_visitors(int) from public, anon;
grant execute on function public.my_profile_visitors(int) to authenticated;
