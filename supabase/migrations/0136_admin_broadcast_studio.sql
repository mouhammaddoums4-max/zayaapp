alter table public.system_notifications
  add column content jsonb not null default '[]'::jsonb,
  add column updated_at timestamptz not null default now();

alter table public.system_notifications
  drop constraint if exists system_notifications_status_check,
  add constraint system_notifications_status_check
    check (status in ('draft', 'published', 'archived')),
  add constraint system_notifications_content_check
    check (case
      when jsonb_typeof(content) = 'array' then jsonb_array_length(content) <= 30
      else false
    end);

create or replace function public.admin_save_system_notification_draft(
  p_notification uuid default null,
  p_kind text default null,
  p_title text default null,
  p_body text default null,
  p_target_url text default null,
  p_content jsonb default '[]'::jsonb
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_id uuid;
  v_old jsonb;
  v_block jsonb;
  v_segment jsonb;
  v_type text;
  v_url text;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  if p_kind not in ('promotion', 'advertisement', 'announcement', 'maintenance', 'event')
     or p_title is null or char_length(btrim(p_title)) not between 3 and 100
     or p_body is null or char_length(btrim(p_body)) not between 1 and 1200
     or (p_target_url is not null and (char_length(p_target_url) > 2048
         or p_target_url !~ '^(https://|zaya://)[^[:space:]]+$')) then
    raise exception 'INVALID_SYSTEM_NOTIFICATION';
  end if;
  if jsonb_typeof(p_content) is distinct from 'array' then
    raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
  end if;
  if jsonb_array_length(p_content) > 30 then
    raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
  end if;

  for v_block in select value from jsonb_array_elements(p_content) loop
    if jsonb_typeof(v_block) is distinct from 'object' then
      raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
    end if;
    v_type := v_block ->> 'type';
    if v_type = 'text' then
      if jsonb_typeof(v_block -> 'segments') is distinct from 'array'
         or jsonb_array_length(v_block -> 'segments') > 100 then
        raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
      end if;
      for v_segment in select value from jsonb_array_elements(v_block -> 'segments') loop
        if jsonb_typeof(v_segment) is distinct from 'object'
           or jsonb_typeof(v_segment -> 'text') is distinct from 'string'
           or char_length(v_segment ->> 'text') > 1000 then
          raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
        end if;
      end loop;
      if coalesce(v_block ->> 'format', 'paragraph') not in ('paragraph', 'heading', 'subheading') then
        raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
      end if;
    elsif v_type in ('image', 'video') then
      v_url := v_block ->> 'url';
      if v_url is null or char_length(v_url) > 2048 or v_url !~ '^https://[^[:space:]]+$'
         or char_length(coalesce(v_block ->> 'caption', '')) > 200
         or (v_type = 'image' and v_block ->> 'link_url' is not null
             and (char_length(v_block ->> 'link_url') > 2048
               or v_block ->> 'link_url' !~ '^(https://|zaya://)[^[:space:]]+$')) then
        raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
      end if;
    elsif v_type = 'button' then
      v_url := v_block ->> 'url';
      if char_length(btrim(coalesce(v_block ->> 'label', ''))) not between 1 and 40
         or v_url is null or char_length(v_url) > 2048
         or v_url !~ '^(https://|zaya://)[^[:space:]]+$' then
        raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
      end if;
    else
      raise exception 'INVALID_SYSTEM_NOTIFICATION_CONTENT';
    end if;
  end loop;

  if p_notification is null then
    insert into public.system_notifications(kind, title, body, target_url, content, status, created_by)
    values (p_kind, btrim(p_title), btrim(p_body), nullif(btrim(p_target_url), ''), p_content, 'draft', v_me)
    returning id into v_id;
    perform public.write_audit('system_notification.draft_save', 'system_notifications', v_id::text, null,
      jsonb_build_object('kind', p_kind, 'title', btrim(p_title)), null);
    return v_id;
  end if;

  select to_jsonb(s) into v_old
  from public.system_notifications s
  where s.id = p_notification and s.status = 'draft'
  for update;
  if v_old is null then raise exception 'DRAFT_NOT_EDITABLE'; end if;

  update public.system_notifications
  set kind = p_kind,
      title = btrim(p_title),
      body = btrim(p_body),
      target_url = nullif(btrim(p_target_url), ''),
      content = p_content,
      updated_at = now()
  where id = p_notification and status = 'draft'
  returning id into v_id;
  if v_id is null then raise exception 'DRAFT_NOT_EDITABLE'; end if;
  perform public.write_audit('system_notification.draft_save', 'system_notifications', v_id::text, v_old,
    jsonb_build_object('kind', p_kind, 'title', btrim(p_title)), null);
  return v_id;
end;
$$;
revoke execute on function public.admin_save_system_notification_draft(uuid, text, text, text, text, jsonb)
  from public, anon;
grant execute on function public.admin_save_system_notification_draft(uuid, text, text, text, text, jsonb)
  to authenticated;

create or replace function public.admin_publish_system_notification_draft(
  p_notification uuid,
  p_starts_at timestamptz default now(),
  p_ends_at timestamptz default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_old jsonb;
  v_status text;
  v_starts_at timestamptz;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  if p_starts_at is null or (p_ends_at is not null and p_ends_at <= p_starts_at) then
    raise exception 'INVALID_SYSTEM_NOTIFICATION';
  end if;

  select to_jsonb(s), s.status into v_old, v_status
  from public.system_notifications s
  where s.id = p_notification
  for update;
  if v_old is null then raise exception 'SYSTEM_NOTIFICATION_NOT_FOUND'; end if;
  if v_status = 'published' then return p_notification; end if;
  if v_status <> 'draft' then raise exception 'DRAFT_NOT_EDITABLE'; end if;

  update public.system_notifications
  set status = 'published', starts_at = p_starts_at, ends_at = p_ends_at, updated_at = now()
  where id = p_notification;
  perform public.write_audit('system_notification.publish', 'system_notifications', p_notification::text, v_old,
    jsonb_build_object('status', 'published', 'starts_at', p_starts_at, 'ends_at', p_ends_at), null);
  return p_notification;
end;
$$;
revoke execute on function public.admin_publish_system_notification_draft(uuid, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.admin_publish_system_notification_draft(uuid, timestamptz, timestamptz)
  to authenticated;

create or replace function public.admin_estimate_system_notification_recipients() returns integer
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  return (select count(*)::int from public.profiles where status = 'active');
end;
$$;
revoke execute on function public.admin_estimate_system_notification_recipients() from public, anon;
grant execute on function public.admin_estimate_system_notification_recipients() to authenticated;

create or replace function public.admin_list_system_notifications(p_limit integer default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  return coalesce((select jsonb_agg(to_jsonb(s) order by s.starts_at desc) from (
    select id, kind, title, body, target_url, content, starts_at, ends_at, status, created_at, updated_at
    from public.system_notifications
    order by starts_at desc, created_at desc
    limit greatest(1, least(coalesce(p_limit, 100), 200))
  ) s), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_system_notifications(integer) from public, anon;
grant execute on function public.admin_list_system_notifications(integer) to authenticated;

create or replace function public.admin_archive_system_notification(p_notification uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_old jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  select to_jsonb(s) into v_old
  from public.system_notifications s
  where s.id = p_notification and s.status in ('draft', 'published')
  for update;
  if v_old is null then return false; end if;
  update public.system_notifications
  set status = 'archived', updated_at = now()
  where id = p_notification and status in ('draft', 'published');
  if not found then return false; end if;
  perform public.write_audit('system_notification.archive', 'system_notifications', p_notification::text,
    v_old, jsonb_build_object('status', 'archived'), null);
  return true;
end;
$$;
revoke execute on function public.admin_archive_system_notification(uuid) from public, anon;
grant execute on function public.admin_archive_system_notification(uuid) to authenticated;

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
revoke execute on function public.my_notifications(int) from public, anon;
grant execute on function public.my_notifications(int) to authenticated;
