-- 0118 — Notifications plus lisibles et appels entrants.
-- 1. Le centre de notifications renvoie la photo principale de la personne seulement quand son nom est déjà
--    visible : match, message, compliment, appel ; visite seulement pour un membre Premium, avec les mêmes règles
--    que la liste des visiteurs (0115). Les likes restent anonymes.
-- 2. Les annonces de l'équipe ZAYA (system_notifications, 0083) reviennent dans my_notifications : la version 0105
--    les avait retirées par erreur, ce qui vidait le fil officiel ZAYA.
-- 3. Appels audio et vidéo : une invitation fait sonner le téléphone de l'autre membre (signal « call » envoyé en
--    push), puis réponse, refus, annulation ou fin. Toutes les règles (match actif, profils vérifiés, blocage,
--    appels activés, fréquence) sont vérifiées ici, côté serveur.

-- ───────────────────────────── Réglages (modifiables sans nouvelle version de l'application)
insert into public.app_config (key, value, description, is_public) values
  ('call_ring_seconds', '45'::jsonb, 'Durée de sonnerie d''un appel entrant avant « appel manqué » (secondes)', true),
  ('calls_per_10_minutes', '8'::jsonb, 'Nombre maximal d''appels lancés par un membre en 10 minutes', false),
  ('calls_keep_days', '90'::jsonb, 'Durée de conservation de l''historique des appels (jours)', false)
on conflict (key) do nothing;

-- ───────────────────────────── Signaux et historique : appels
alter table public.member_signals drop constraint if exists member_signals_kind_check;
alter table public.member_signals add constraint member_signals_kind_check
  check (kind in ('like', 'match', 'message', 'photo', 'premium', 'profile', 'visit', 'wallet', 'verification',
                  'flower', 'call', 'call_update'));

alter table public.member_notifications drop constraint if exists member_notifications_kind_check;
alter table public.member_notifications add constraint member_notifications_kind_check
  check (kind in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call'));

-- ───────────────────────────── Invitations d'appel
create table public.call_invites (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  caller_id uuid not null references public.profiles (id) on delete cascade,
  callee_id uuid not null references public.profiles (id) on delete cascade,
  call_type text not null check (call_type in ('audio', 'video')),
  status text not null default 'ringing'
    check (status in ('ringing', 'accepted', 'declined', 'cancelled', 'missed', 'ended')),
  created_at timestamptz not null default now(),
  answered_at timestamptz,
  ended_at timestamptz,
  check (caller_id <> callee_id)
);
create index call_invites_callee_idx on public.call_invites (callee_id, created_at desc);
create index call_invites_caller_idx on public.call_invites (caller_id, created_at desc);
create index call_invites_match_idx on public.call_invites (match_id, created_at desc);
alter table public.call_invites enable row level security;
create policy call_invites_participants on public.call_invites for select to authenticated
  using (auth.uid() in (caller_id, callee_id));
revoke all on public.call_invites from anon;
revoke insert, update, delete on public.call_invites from authenticated;
grant select on public.call_invites to authenticated;

-- Un appel qui sonne depuis plus longtemps que la durée réglée est un appel manqué, même si personne ne l'a clos.
create function public.call_effective_status(p_call public.call_invites) returns text
language sql stable security definer set search_path = public as $$
  select case
    when p_call.status = 'ringing'
         and p_call.created_at < now() - make_interval(secs => greatest(15, least(cfg_int('call_ring_seconds', 45), 120)))
      then 'missed'
    else p_call.status
  end;
$$;
revoke execute on function public.call_effective_status(public.call_invites) from public, anon, authenticated;

-- Photo principale publique et approuvée d'un membre (la même que dans la liste des conversations).
create function public.member_main_photo_path(p_user uuid) returns text
language sql stable security definer set search_path = public as $$
  select ph.storage_path from profile_photos ph
  where ph.user_id = p_user and ph.moderation = 'approved' and ph.visibility = 'public'
  order by ph.position limit 1;
$$;
revoke execute on function public.member_main_photo_path(uuid) from public, anon, authenticated;

create function public.start_call(p_match uuid, p_video boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_match matches%rowtype;
  v_callee uuid;
  v_call uuid;
  v_previous call_invites%rowtype;
  v_ring int := greatest(15, least(cfg_int('call_ring_seconds', 45), 120));
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('calls_enabled', false) then raise exception 'CALLS_DISABLED'; end if;
  select * into v_match from matches where id = p_match and ended_at is null;
  if not found or v_me not in (v_match.user_a, v_match.user_b) then raise exception 'ACTIVE_MATCH_REQUIRED'; end if;
  v_callee := case when v_match.user_a = v_me then v_match.user_b else v_match.user_a end;
  if blocked_between(v_me, v_callee) then raise exception 'ACTIVE_MATCH_REQUIRED'; end if;
  if (select count(*) from profiles
      where id in (v_me, v_callee) and status = 'active' and verification_status = 'approved') <> 2 then
    raise exception 'VERIFIED_MATCH_REQUIRED';
  end if;
  if (select count(*) from call_invites where caller_id = v_me and created_at > now() - interval '10 minutes')
     >= greatest(1, cfg_int('calls_per_10_minutes', 8)) then
    raise exception 'CALL_RATE_LIMITED';
  end if;

  delete from call_invites where created_at < now() - make_interval(days => greatest(1, cfg_int('calls_keep_days', 90)));

  -- Un seul appel qui sonne à la fois dans une conversation : le précédent est clos et son alerte retirée.
  for v_previous in
    select * from call_invites where match_id = p_match and status = 'ringing' for update
  loop
    update call_invites
      set status = case when call_effective_status(v_previous) = 'missed' then 'missed' else 'cancelled' end,
          ended_at = now()
      where id = v_previous.id;
    perform signal_member_event(v_previous.callee_id, 'call_update', v_previous.caller_id, v_previous.id);
  end loop;

  insert into call_invites (match_id, caller_id, callee_id, call_type)
    values (p_match, v_me, v_callee, case when p_video then 'video' else 'audio' end)
    returning id into v_call;
  perform signal_member_event(v_callee, 'call', v_me, v_call);
  return jsonb_build_object('call_id', v_call, 'ring_seconds', v_ring,
                            'call_type', case when p_video then 'video' else 'audio' end);
end;
$$;
revoke execute on function public.start_call(uuid, boolean) from public, anon;
grant execute on function public.start_call(uuid, boolean) to authenticated;

-- Détail d'un appel pour l'un de ses deux participants ; sans identifiant : le dernier appel qui me sonne.
create function public.call_details(p_call uuid default null) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'call_id', c.id, 'match_id', c.match_id, 'call_type', c.call_type,
    'status', call_effective_status(c), 'incoming', c.callee_id = auth.uid(),
    'other_id', other.id, 'other_name', other.display_name,
    'other_photo_path', member_main_photo_path(other.id),
    'created_at', c.created_at,
    'ring_seconds', greatest(15, least(cfg_int('call_ring_seconds', 45), 120)))
  from call_invites c
  join matches m on m.id = c.match_id and m.ended_at is null
  join profiles other on other.id = case when c.caller_id = auth.uid() then c.callee_id else c.caller_id end
                      and other.status = 'active'
  where auth.uid() in (c.caller_id, c.callee_id)
    and not blocked_between(c.caller_id, c.callee_id)
    and (case when p_call is null
              then c.callee_id = auth.uid() and call_effective_status(c) = 'ringing'
              else c.id = p_call end)
  order by c.created_at desc
  limit 1;
$$;
revoke execute on function public.call_details(uuid) from public, anon;
grant execute on function public.call_details(uuid) to authenticated;

create function public.answer_call(p_call uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_call call_invites%rowtype;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_call from call_invites where id = p_call for update;
  if not found or v_call.callee_id <> auth.uid() then raise exception 'CALL_NOT_FOUND'; end if;
  if call_effective_status(v_call) <> 'ringing'
     or blocked_between(v_call.caller_id, v_call.callee_id)
     or not exists (select 1 from matches m where m.id = v_call.match_id and m.ended_at is null) then
    raise exception 'CALL_NOT_AVAILABLE';
  end if;
  update call_invites set status = 'accepted', answered_at = now() where id = p_call;
  update member_notifications set read_at = coalesce(read_at, now())
    where user_id = auth.uid() and kind = 'call' and entity_id = p_call;
  perform signal_member_event(v_call.caller_id, 'call_update', auth.uid(), p_call);
  return call_details(p_call);
end;
$$;
revoke execute on function public.answer_call(uuid) from public, anon;
grant execute on function public.answer_call(uuid) to authenticated;

-- Raccrocher : annule (appelant), refuse (appelé) ou termine un appel en cours. Renvoie l'état final.
create function public.end_call(p_call uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_call call_invites%rowtype;
  v_status text;
  v_next text;
  v_other uuid;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_call from call_invites where id = p_call for update;
  if not found or auth.uid() not in (v_call.caller_id, v_call.callee_id) then raise exception 'CALL_NOT_FOUND'; end if;
  v_status := call_effective_status(v_call);
  v_next := case
    when v_status = 'ringing' and auth.uid() = v_call.caller_id then 'cancelled'
    when v_status = 'ringing' then 'declined'
    when v_status = 'accepted' then 'ended'
  end;
  if v_next is null then
    if v_status = 'missed' and v_call.status = 'ringing' then
      update call_invites set status = 'missed', ended_at = now() where id = p_call;
    end if;
    return v_status;
  end if;
  update call_invites set status = v_next, ended_at = now() where id = p_call;
  if v_next = 'declined' then
    update member_notifications set read_at = coalesce(read_at, now())
      where user_id = auth.uid() and kind = 'call' and entity_id = p_call;
  end if;
  v_other := case when auth.uid() = v_call.caller_id then v_call.callee_id else v_call.caller_id end;
  perform signal_member_event(v_other, 'call_update', auth.uid(), p_call);
  return v_next;
end;
$$;
revoke execute on function public.end_call(uuid) from public, anon;
grant execute on function public.end_call(uuid) to authenticated;

-- ───────────────────────────── Historique : l'appel entrant devient une ligne (appel manqué ou reçu)
create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call')
     or not exists (select 1 from public.profiles where id = new.user_id) then
    return null;
  end if;
  update public.member_notifications set count = count + 1, updated_at = now()
  where id = (
    select n.id from public.member_notifications n
    where n.user_id = new.user_id and n.kind = new.kind and n.read_at is null
      and n.actor_id is not distinct from new.actor_id
      and n.entity_id is not distinct from new.entity_id
      and n.updated_at > now() - make_interval(hours => public.cfg_int('notifications_group_hours', 12))
    order by n.updated_at desc limit 1
  );
  if not found then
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

-- ───────────────────────────── Centre de notifications : nom et photo visibles selon les mêmes règles qu'ailleurs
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
        'target_url', s.target_url, 'source_name', null, 'source_photo_path', null, 'entity_id', null) as item
    from system_notifications s
    left join system_notification_reads r on r.notification_id = s.id and r.user_id = auth.uid()
    where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
  )
  select coalesce(jsonb_agg(item order by sort_at desc), '[]'::jsonb)
  from (select item, sort_at from rows order by sort_at desc
        limit greatest(1, least(coalesce(p_limit, 50), 200))) recent;
$$;
revoke execute on function public.my_notifications(int) from public, anon;
grant execute on function public.my_notifications(int) to authenticated;
