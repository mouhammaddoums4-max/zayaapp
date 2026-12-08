-- ZAYA — MISE À JOUR : sondages du Foyer, compliments après match et notifications de visite.
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

-- ═════════════════════════════ 0143_foyer_polls.sql
do $zaya$
begin
  if to_regclass('public.community_polls') is not null and to_regprocedure('public.vote_community_poll(uuid,uuid)') is not null then
    raise notice '0143_foyer_polls : déjà présente, ignorée';
  else
    execute $m0143$
-- Sondages sécurisés du Foyer : choix unique, vote modifiable jusqu'à la clôture.
insert into public.app_config (key, value, description, is_public) values
  ('community_poll_max_options', '6'::jsonb, 'Nombre maximal de choix dans un sondage du Foyer', true),
  ('community_poll_duration_hours', '168'::jsonb, 'Durée d’un sondage du Foyer en heures', true)
on conflict (key) do nothing;

create table public.community_polls (
  post_id uuid primary key references public.posts(id) on delete cascade,
  ends_at timestamptz not null,
  created_at timestamptz not null default now()
);
create table public.community_poll_options (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.community_polls(post_id) on delete cascade,
  label text not null check (char_length(btrim(label)) between 1 and 80),
  position smallint not null check (position between 1 and 20),
  unique (poll_id, position),
  unique (poll_id, id)
);
create table public.community_poll_votes (
  poll_id uuid not null references public.community_polls(post_id) on delete cascade,
  option_id uuid not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  voted_at timestamptz not null default now(),
  primary key (poll_id, user_id),
  foreign key (poll_id, option_id) references public.community_poll_options(poll_id, id) on delete cascade
);
create index community_poll_votes_option_idx on public.community_poll_votes(poll_id, option_id);

alter table public.community_polls enable row level security;
alter table public.community_poll_options enable row level security;
alter table public.community_poll_votes enable row level security;
revoke all on public.community_polls, public.community_poll_options, public.community_poll_votes from public, anon, authenticated;

create or replace function public.create_poll_post(p_community uuid, p_question text, p_options text[])
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me public.profiles := public.community_guard(true);
  v_question text := btrim(coalesce(p_question, ''));
  v_option text;
  v_category text;
  v_created jsonb;
  v_post uuid;
  v_max integer := public.cfg_int('community_poll_max_options', 6);
  v_duration integer := public.cfg_int('community_poll_duration_hours', 168);
begin
  if p_options is null or cardinality(p_options) < 2 or cardinality(p_options) > v_max then
    raise exception 'INVALID_POLL_OPTIONS';
  end if;
  if exists (
    select 1 from unnest(p_options) as x(value)
    where char_length(btrim(coalesce(x.value, ''))) not between 1 and 80
  ) or (select count(distinct lower(btrim(x.value))) from unnest(p_options) as x(value)) <> cardinality(p_options) then
    raise exception 'INVALID_POLL_OPTIONS';
  end if;
  v_category := public.community_violation(v_question);
  if v_category is not null then
    insert into public.message_violations(user_id, category, context) values (v_me.id, v_category, 'post');
    return jsonb_build_object('status', 'blocked', 'category', v_category);
  end if;
  foreach v_option in array p_options loop
    v_category := public.community_violation(v_option);
    if v_category is not null then
      insert into public.message_violations(user_id, category, context) values (v_me.id, v_category, 'post');
      return jsonb_build_object('status', 'blocked', 'category', v_category);
    end if;
  end loop;

  v_created := public.create_post(p_community, 'question'::public.post_kind, v_question);
  if v_created ->> 'status' <> 'published' then return v_created; end if;
  v_post := (v_created ->> 'id')::uuid;
  insert into public.community_polls(post_id, ends_at)
  values (v_post, now() + make_interval(hours => greatest(1, least(v_duration, 8760))));
  insert into public.community_poll_options(poll_id, label, position)
  select v_post, btrim(x.value), x.ordinality::smallint
    from unnest(p_options) with ordinality as x(value, ordinality);
  return v_created;
end;
$$;

create or replace function public.community_polls(p_post_ids uuid[])
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me public.profiles := public.community_guard(false);
begin
  if coalesce(cardinality(p_post_ids), 0) > 50 then raise exception 'INVALID_POLL_QUERY'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'post_id', poll.post_id,
      'ends_at', poll.ends_at,
      'closed', poll.ends_at <= now(),
      'my_option_id', (select vote.option_id from public.community_poll_votes vote
                       where vote.poll_id = poll.post_id and vote.user_id = v_me.id),
      'options', (select jsonb_agg(jsonb_build_object(
          'id', option.id, 'label', option.label,
          'votes', (select count(*)::integer from public.community_poll_votes vote
                   where vote.poll_id = poll.post_id and vote.option_id = option.id)
        ) order by option.position)
        from public.community_poll_options option where option.poll_id = poll.post_id)
    ) order by post.created_at desc)
    from public.community_polls poll
    join public.posts post on post.id = poll.post_id
    where poll.post_id = any(coalesce(p_post_ids, '{}'::uuid[]))
      and public.post_visible(post, v_me.id)
  ), '[]'::jsonb);
end;
$$;

create or replace function public.vote_community_poll(p_post uuid, p_option uuid)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me public.profiles := public.community_guard(false);
  v_poll public.community_polls%rowtype;
  v_post public.posts%rowtype;
begin
  select * into v_poll from public.community_polls where post_id = p_post for update;
  select * into v_post from public.posts where id = p_post;
  if not found or v_poll.post_id is null or not public.post_visible(v_post, v_me.id) then
    raise exception 'POST_NOT_FOUND';
  end if;
  if v_poll.ends_at <= now() then raise exception 'POLL_CLOSED'; end if;
  if not exists (select 1 from public.community_poll_options where poll_id = p_post and id = p_option) then
    raise exception 'INVALID_POLL_OPTION';
  end if;
  insert into public.community_poll_votes(poll_id, option_id, user_id)
  values (p_post, p_option, v_me.id)
  on conflict (poll_id, user_id) do update set option_id = excluded.option_id, voted_at = now();
  return public.community_polls(array[p_post]);
end;
$$;

revoke execute on function public.create_poll_post(uuid, text, text[]), public.community_polls(uuid[]),
  public.vote_community_poll(uuid, uuid) from public, anon;
grant execute on function public.create_poll_post(uuid, text, text[]), public.community_polls(uuid[]),
  public.vote_community_poll(uuid, uuid) to authenticated;
$m0143$;
    raise notice '0143_foyer_polls : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0144_block_compliments_after_match.sql
do $zaya$
begin
  if position('MATCH_ALREADY_EXISTS' in pg_get_functiondef('public.send_flower(uuid,text)'::regprocedure)) > 0 then
    raise notice '0144_block_compliments_after_match : déjà présente, ignorée';
  else
    execute $m0144$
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
$m0144$;
    raise notice '0144_block_compliments_after_match : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0145_profile_visit_notifications_each_view.sql
do $zaya$
begin
  if position('new.kind = ''visit''' in pg_get_functiondef('public.notification_from_signal()'::regprocedure)) > 0 and position('if not new.discreet' in lower(pg_get_functiondef('public.signals_after_change()'::regprocedure))) > 0 and position('insert into public.profile_views' in lower(pg_get_functiondef('public.record_profile_view(uuid)'::regprocedure))) > 0 then
    raise notice '0145_profile_visit_notifications_each_view : déjà présente, ignorée';
  else
    execute $m0145$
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
$m0145$;
    raise notice '0145_profile_visit_notifications_each_view : appliquée';
  end if;
end $zaya$;

commit;
