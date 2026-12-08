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
