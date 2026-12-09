-- 0152 : anniversaires — corrections demandées par le propriétaire (09/12/2026).
-- 1. Souhait de ZAYA dès que le membre OUVRE l'application le jour de son anniversaire (la tâche de 9h05 ne voyait
--    pas un membre inscrit ou actif plus tard dans la journée).
-- 2. N'importe quel membre peut souhaiter un joyeux anniversaire à un autre, SANS match, et même en retard.
--    Une seule fois par an et par destinataire.

-- ───────────── 1. Souhait immédiat de ZAYA (appelé à l'ouverture de l'application)
create function public.ensure_my_birthday_wish() returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then return false; end if;
  if not exists (
    select 1 from public.profiles p
     where p.id = v_me and p.status = 'active' and p.birth_date is not null
       and extract(month from p.birth_date) = extract(month from current_date)
       and extract(day from p.birth_date) = extract(day from current_date)) then
    return false;
  end if;
  if exists (select 1 from public.birthday_self_wishes w where w.user_id = v_me and w.wished_on = current_date) then
    return false;
  end if;
  insert into public.birthday_self_wishes (user_id, wished_on) values (v_me, current_date) on conflict do nothing;
  perform public.signal_member_event(v_me, 'birthday_wish', null, null);
  return true;
end;
$$;
revoke execute on function public.ensure_my_birthday_wish() from public, anon;
grant execute on function public.ensure_my_birthday_wish() to authenticated;

-- ───────────── 2. Souhait entre membres (sans match, en retard permis)
create table public.birthday_peer_wishes (
  from_user uuid not null references public.profiles (id) on delete cascade,
  to_user uuid not null references public.profiles (id) on delete cascade,
  wished_year int not null,
  created_at timestamptz not null default now(),
  primary key (from_user, to_user, wished_year),
  check (from_user <> to_user)
);
alter table public.birthday_peer_wishes enable row level security;
revoke all on public.birthday_peer_wishes from public, anon, authenticated;

create function public.send_birthday_wish(p_target uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_year int := extract(year from current_date)::int;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if v_me = p_target then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from public.profiles where id = v_me and status = 'active') then
    raise exception 'PROFILE_NOT_ACTIVE';
  end if;
  if not exists (select 1 from public.profiles where id = p_target and status = 'active') then
    raise exception 'TARGET_UNAVAILABLE';
  end if;
  if public.blocked_between(v_me, p_target) then raise exception 'TARGET_UNAVAILABLE'; end if;
  -- Une seule fois par an et par destinataire.
  insert into public.birthday_peer_wishes (from_user, to_user, wished_year)
    values (v_me, p_target, v_year) on conflict do nothing;
  if not found then return jsonb_build_object('status', 'already_wished'); end if;
  perform public.signal_member_event(p_target, 'birthday_wish', v_me, null);
  return jsonb_build_object('status', 'sent');
end;
$$;
revoke execute on function public.send_birthday_wish(uuid) from public, anon;
grant execute on function public.send_birthday_wish(uuid) to authenticated;

-- ───────────── Afficher le nom de celui qui souhaite (source_name) pour 'birthday_wish' entre membres.
-- Repris de 0136, avec le seul ajout du cas 'birthday_wish' (le souhait de ZAYA a actor_id null : pas de nom).
create or replace function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security definer set search_path = public as $$
  with mine as (
    select n.*,
      case
        when n.actor_id is null then false
        when n.kind in ('message', 'match') then exists (
          select 1 from matches m
          where m.id = n.entity_id and m.ended_at is null
            and auth.uid() in (m.user_a, m.user_b) and n.actor_id in (m.user_a, m.user_b)
            and not blocked_between(m.user_a, m.user_b))
        when n.kind = 'flower' then exists (
          select 1 from interests i
          where i.id = n.entity_id and i.to_user = auth.uid() and i.from_user = n.actor_id
            and i.is_flower and not blocked_between(i.from_user, i.to_user))
        when n.kind = 'call' then exists (
          select 1 from call_invites c
          join matches m on m.id = c.match_id and m.ended_at is null
          where c.id = n.entity_id and c.callee_id = auth.uid() and c.caller_id = n.actor_id
            and not blocked_between(c.caller_id, c.callee_id))
        when n.kind = 'birthday_wish' then exists (
          select 1 from profiles s
          where s.id = n.actor_id and s.status = 'active'
            and not blocked_between(n.actor_id, auth.uid()))
        when n.kind = 'visit' then is_premium(auth.uid()) and exists (
          select 1 from profile_views v
          join profiles visitor on visitor.id = v.viewer
          where v.viewed = auth.uid() and v.viewer = n.actor_id
            and not v.discreet and not visitor.discreet_browsing
            and v.viewed_at >= now() - interval '30 days'
            and is_discoverable(v.viewer)
            and not blocked_between(v.viewer, auth.uid()))
        else false
      end as source_visible
    from member_notifications n
    where n.user_id = auth.uid()
    order by n.updated_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 200))
  ),
  rows as (
    select m.updated_at as sort_at,
      jsonb_build_object(
        'id', m.id, 'kind', m.kind, 'count', m.count, 'at', m.updated_at, 'read', m.read_at is not null,
        'entity_id', m.entity_id, 'system', false,
        'source_name', case when m.source_visible then p.display_name end,
        'source_photo_path', case when m.source_visible and p.id is not null then member_main_photo_path(p.id) end,
        'call_type', c.call_type,
        'call_status', case when c.id is not null then call_effective_status(c) end) as item
    from mine m
    left join profiles p on p.id = m.actor_id and p.status = 'active'
    left join call_invites c on m.kind = 'call' and c.id = m.entity_id and c.callee_id = auth.uid()
    union all
    select s.starts_at as sort_at,
      jsonb_build_object('id', s.id, 'kind', s.kind, 'count', 1, 'at', s.starts_at,
        'read', r.notification_id is not null, 'system', true, 'title', s.title, 'body', s.body,
        'target_url', s.target_url, 'content', s.content,
        'source_name', null, 'source_photo_path', null, 'entity_id', null) as item
    from system_notifications s
    left join system_notification_reads r on r.notification_id = s.id and r.user_id = auth.uid()
    where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
  )
  select coalesce(jsonb_agg(item order by sort_at desc), '[]'::jsonb)
  from (select item, sort_at from rows order by sort_at desc
        limit greatest(1, least(coalesce(p_limit, 50), 200))) recent;
$$;
