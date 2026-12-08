-- Publications anonymes du Foyer. L'identité est masquée dans la réponse RPC elle-même.
alter table public.posts add column if not exists is_anonymous boolean not null default false;

create or replace function public.post_query(
  p_viewer uuid, p_post uuid, p_community uuid, p_joined_only boolean,
  p_saved_only boolean, p_before timestamptz, p_limit int
)
returns table (
  post_id uuid, community_id uuid, community_name text, author_id uuid, author_name text, author_verified boolean,
  kind public.post_kind, body text, comments_enabled boolean, created_at timestamptz, edited boolean,
  reaction_count int, comment_count int, reacted boolean, saved boolean, is_mine boolean
)
language sql stable security definer set search_path = public as $$
  select p.id, p.community_id, c.name,
         case when p.is_anonymous then null else p.author_id end,
         case when p.is_anonymous then 'Membre anonyme' else a.display_name end,
         case when p.is_anonymous then false else a.verification_status = 'approved' end,
         p.kind, p.body, p.comments_enabled, p.created_at, p.edited_at is not null,
         (select count(*)::int from public.post_reactions r where r.post_id = p.id),
         (select count(*)::int from public.comments x where x.post_id = p.id and public.comment_visible(x, p_viewer)),
         exists (select 1 from public.post_reactions r where r.post_id = p.id and r.user_id = p_viewer),
         exists (select 1 from public.saved_posts s where s.post_id = p.id and s.user_id = p_viewer),
         p.author_id = p_viewer
  from public.posts p
  join public.communities c on c.id = p.community_id
  join public.profiles a on a.id = p.author_id
  where (p_post is null or p.id = p_post)
    and (p_community is null or p.community_id = p_community)
    and (not p_joined_only or exists (
      select 1 from public.community_members m where m.community_id = p.community_id and m.user_id = p_viewer
    ))
    and (not p_saved_only or exists (select 1 from public.saved_posts s2 where s2.post_id = p.id and s2.user_id = p_viewer))
    and (p_before is null or p.created_at < p_before)
    and public.post_visible(p, p_viewer)
  order by p.created_at desc
  limit least(greatest(p_limit, 1), 50);
$$;

create or replace function public.create_community_post(
  p_community uuid, p_kind public.post_kind, p_body text, p_anonymous boolean default false
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_result jsonb;
begin
  v_result := public.create_post(p_community, p_kind, p_body);
  if v_result ->> 'status' = 'published' and coalesce(p_anonymous, false) then
    update public.posts set is_anonymous = true where id = (v_result ->> 'id')::uuid and author_id = auth.uid();
  end if;
  return v_result;
end;
$$;

drop function public.create_poll_post(uuid, text, text[]);
create function public.create_poll_post(p_community uuid, p_question text, p_options text[], p_anonymous boolean default false)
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
  if p_options is null or cardinality(p_options) < 2 or cardinality(p_options) > v_max then raise exception 'INVALID_POLL_OPTIONS'; end if;
  if exists (select 1 from unnest(p_options) as x(value) where char_length(btrim(coalesce(x.value, ''))) not between 1 and 80)
     or (select count(distinct lower(btrim(x.value))) from unnest(p_options) as x(value)) <> cardinality(p_options) then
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
  if coalesce(p_anonymous, false) then update public.posts set is_anonymous = true where id = v_post and author_id = v_me.id; end if;
  insert into public.community_polls(post_id, ends_at)
    values (v_post, now() + make_interval(hours => greatest(1, least(v_duration, 8760))));
  insert into public.community_poll_options(poll_id, label, position)
    select v_post, btrim(x.value), x.ordinality::smallint from unnest(p_options) with ordinality as x(value, ordinality);
  return v_created;
end;
$$;

revoke execute on function public.create_community_post(uuid, public.post_kind, text, boolean) from public, anon;
grant execute on function public.create_community_post(uuid, public.post_kind, text, boolean) to authenticated;
revoke execute on function public.create_poll_post(uuid, text, text[], boolean) from public, anon;
grant execute on function public.create_poll_post(uuid, text, text[], boolean) to authenticated;

notify pgrst, 'reload schema';
