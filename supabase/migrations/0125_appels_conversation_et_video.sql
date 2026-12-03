-- 0125 — Déblocage progressif, accès LiveKit lié à une invitation et historique d'appel dans la conversation.
-- Le seuil est administrable ; chaque membre doit avoir envoyé au moins ce nombre de messages.
insert into public.app_config (key, value, description, is_public) values
  ('calls_unlock_messages_per_member', '2'::jsonb,
   'Nombre de messages envoyés par chacun avant d’autoriser les appels', true)
on conflict (key) do nothing;

create or replace function public.start_call(p_match uuid, p_video boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_match matches%rowtype;
  v_callee uuid;
  v_call uuid;
  v_previous call_invites%rowtype;
  v_ring int := greatest(15, least(cfg_int('call_ring_seconds', 45), 120));
  v_messages_per_member int := greatest(1, least(cfg_int('calls_unlock_messages_per_member', 2), 20));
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
  if (select count(*) from messages msg
      where msg.match_id = p_match and msg.sender_id = v_me and msg.unsent_at is null
        and msg.message_kind <> 'call'
        and not exists (select 1 from message_hidden h where h.message_id = msg.id and h.user_id = v_me))
     < v_messages_per_member
     or
     (select count(*) from messages msg
      where msg.match_id = p_match and msg.sender_id = v_callee and msg.unsent_at is null
        and msg.message_kind <> 'call'
        and not exists (select 1 from message_hidden h where h.message_id = msg.id and h.user_id = v_callee))
     < v_messages_per_member then
    raise exception 'CALL_NOT_UNLOCKED';
  end if;
  if (select count(*) from call_invites where caller_id = v_me and created_at > now() - interval '10 minutes')
     >= greatest(1, cfg_int('calls_per_10_minutes', 8)) then
    raise exception 'CALL_RATE_LIMITED';
  end if;

  delete from call_invites where created_at < now() - make_interval(days => greatest(1, cfg_int('calls_keep_days', 90)));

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

-- Utilisé exclusivement par livekit-token avec service_role : un jeton n'est valable que pour une invitation
-- réelle, un membre autorisé, un match vérifié et un échange déjà débloqué.
create or replace function public.can_join_call(p_match uuid, p_call uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from call_invites c
    join matches m on m.id = c.match_id and m.ended_at is null
    join profiles a on a.id = m.user_a and a.status = 'active' and a.verification_status = 'approved'
    join profiles b on b.id = m.user_b and b.status = 'active' and b.verification_status = 'approved'
    where c.id = p_call and c.match_id = p_match and not blocked_between(m.user_a, m.user_b)
      and cfg_bool('calls_enabled', false)
      and (
        (p_user = c.caller_id and c.status in ('ringing', 'accepted'))
        or (p_user = c.callee_id and c.status = 'accepted')
      )
      and (
        select count(*) from messages msg
        where msg.match_id = p_match and msg.sender_id = m.user_a and msg.unsent_at is null
          and msg.message_kind <> 'call'
          and not exists (select 1 from message_hidden h where h.message_id = msg.id and h.user_id = m.user_a)
      ) >= greatest(1, least(cfg_int('calls_unlock_messages_per_member', 2), 20))
      and (
        select count(*) from messages msg
        where msg.match_id = p_match and msg.sender_id = m.user_b and msg.unsent_at is null
          and msg.message_kind <> 'call'
          and not exists (select 1 from message_hidden h where h.message_id = msg.id and h.user_id = m.user_b)
      ) >= greatest(1, least(cfg_int('calls_unlock_messages_per_member', 2), 20))
  );
$$;
revoke all on function public.can_join_call(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.can_join_call(uuid, uuid, uuid) to service_role;

-- Une mise à niveau audio → vidéo est volontaire et ne peut concerner qu'un appel accepté.
create function public.enable_call_video(p_call uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_call call_invites%rowtype;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_call from call_invites where id = p_call for update;
  if not found or auth.uid() not in (v_call.caller_id, v_call.callee_id) then raise exception 'CALL_NOT_FOUND'; end if;
  if v_call.status <> 'accepted'
     or not exists (select 1 from matches m where m.id = v_call.match_id and m.ended_at is null)
     or blocked_between(v_call.caller_id, v_call.callee_id)
     or not cfg_bool('calls_enabled', false) then
    raise exception 'CALL_NOT_AVAILABLE';
  end if;
  update call_invites set call_type = 'video' where id = p_call and call_type <> 'video';
end;
$$;
revoke execute on function public.enable_call_video(uuid) from public, anon;
grant execute on function public.enable_call_video(uuid) to authenticated;

-- Les mises à jour d'état de l'invitation alimentent le fil de conversation en temps réel.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'call_invites'
     ) then
    alter publication supabase_realtime add table public.call_invites;
  end if;
end;
$$;
