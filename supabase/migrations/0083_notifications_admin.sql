-- Notifications système publiées par l'administration : annonces, promotions, publicité et événements.
-- Les campagnes sont générales, sans ciblage à partir des profils sensibles ou des conversations.

create table public.system_notifications (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('promotion', 'advertisement', 'announcement', 'maintenance', 'event')),
  title text not null check (char_length(btrim(title)) between 3 and 100),
  body text not null check (char_length(btrim(body)) between 1 and 1200),
  target_url text check (target_url is null or (char_length(target_url) <= 2048 and target_url ~ '^(https://|zaya://)[^[:space:]]+$')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  status text not null default 'published' check (status in ('published', 'archived')),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  check (ends_at is null or ends_at > starts_at)
);
create index system_notifications_live_idx on public.system_notifications (starts_at desc)
  where status = 'published';
alter table public.system_notifications enable row level security;
revoke all on public.system_notifications from public, anon, authenticated;

create table public.system_notification_reads (
  notification_id uuid not null references public.system_notifications(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key (notification_id, user_id)
);
alter table public.system_notification_reads enable row level security;
revoke all on public.system_notification_reads from public, anon, authenticated;

create function public.can_manage_system_notifications() returns boolean
language sql stable security definer set search_path = public as $$
  select public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]);
$$;
revoke execute on function public.can_manage_system_notifications() from public, anon;
grant execute on function public.can_manage_system_notifications() to authenticated;

create function public.admin_publish_system_notification(
  p_kind text, p_title text, p_body text, p_target_url text default null,
  p_starts_at timestamptz default now(), p_ends_at timestamptz default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_id uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  if p_kind not in ('promotion', 'advertisement', 'announcement', 'maintenance', 'event')
     or p_title is null or char_length(btrim(p_title)) not between 3 and 100
     or p_body is null or char_length(btrim(p_body)) not between 1 and 1200
     or (p_target_url is not null and (char_length(p_target_url) > 2048
         or p_target_url !~ '^(https://|zaya://)[^[:space:]]+$'))
     or p_starts_at is null or (p_ends_at is not null and p_ends_at <= p_starts_at) then
    raise exception 'INVALID_SYSTEM_NOTIFICATION';
  end if;

  insert into public.system_notifications(kind, title, body, target_url, starts_at, ends_at, created_by)
    values (p_kind, btrim(p_title), btrim(p_body), nullif(btrim(p_target_url), ''), p_starts_at, p_ends_at, v_me)
    returning id into v_id;
  perform public.write_audit('system_notification.publish', 'system_notifications', v_id::text, null,
    jsonb_build_object('kind', p_kind, 'title', btrim(p_title), 'starts_at', p_starts_at, 'ends_at', p_ends_at), null);
  return v_id;
end;
$$;
revoke execute on function public.admin_publish_system_notification(text, text, text, text, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.admin_publish_system_notification(text, text, text, text, timestamptz, timestamptz)
  to authenticated;

create function public.admin_archive_system_notification(p_notification uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_old jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.can_manage_system_notifications() then raise exception 'FORBIDDEN'; end if;
  select to_jsonb(s) into v_old from public.system_notifications s where s.id = p_notification for update;
  if v_old is null then return false; end if;
  update public.system_notifications set status = 'archived' where id = p_notification and status = 'published';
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
  with rows as (
    select n.updated_at as sort_at,
      jsonb_build_object('id', n.id, 'kind', n.kind, 'count', n.count, 'at', n.updated_at,
        'read', n.read_at is not null, 'entity_id', n.entity_id, 'system', false,
        'source_name', case
          when n.kind in ('message', 'match') and exists (
            select 1 from matches m where m.id = n.entity_id and m.ended_at is null
              and auth.uid() in (m.user_a, m.user_b) and n.actor_id in (m.user_a, m.user_b)
              and not blocked_between(m.user_a, m.user_b)
          ) then (select p.display_name from profiles p where p.id = n.actor_id and p.status = 'active')
          else null end) as item
    from public.member_notifications n where n.user_id = auth.uid()
    union all
    select s.starts_at as sort_at,
      jsonb_build_object('id', s.id, 'kind', s.kind, 'count', 1, 'at', s.starts_at,
        'read', r.notification_id is not null, 'system', true, 'title', s.title, 'body', s.body,
        'target_url', s.target_url, 'source_name', null, 'entity_id', null) as item
    from public.system_notifications s
    left join public.system_notification_reads r on r.notification_id = s.id and r.user_id = auth.uid()
    where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
  )
  select coalesce(jsonb_agg(item order by sort_at desc), '[]'::jsonb)
  from (select item, sort_at from rows order by sort_at desc limit greatest(1, least(coalesce(p_limit, 50), 200))) recent;
$$;

create or replace function public.unread_notifications_count() returns int
language sql stable security definer set search_path = public as $$
  select (
    coalesce((select sum(n.count)::int from public.member_notifications n
      where n.user_id = auth.uid() and n.read_at is null), 0)
    + (select count(*)::int from public.system_notifications s
      where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
        and not exists (select 1 from public.system_notification_reads r
          where r.notification_id = s.id and r.user_id = auth.uid()))
  );
$$;

create function public.mark_notification_read(p_id text, p_system boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_system then
    insert into public.system_notification_reads(notification_id, user_id)
      select s.id, auth.uid() from public.system_notifications s
      where s.id = p_id::uuid and s.status = 'published'
        and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
    on conflict (notification_id, user_id) do nothing;
    return found;
  end if;
  update public.member_notifications set read_at = coalesce(read_at, now())
    where id = p_id::bigint and user_id = auth.uid();
  return found;
end;
$$;

create or replace function public.mark_notifications_read() returns int
language plpgsql security definer set search_path = public as $$
declare v_n int; v_system int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  update public.member_notifications set read_at = now() where user_id = auth.uid() and read_at is null;
  get diagnostics v_n = row_count;
  insert into public.system_notification_reads(notification_id, user_id)
    select s.id, auth.uid() from public.system_notifications s
    where s.status = 'published' and s.starts_at <= now() and (s.ends_at is null or s.ends_at > now())
      and not exists (select 1 from public.system_notification_reads r
        where r.notification_id = s.id and r.user_id = auth.uid())
  on conflict (notification_id, user_id) do nothing;
  get diagnostics v_system = row_count;
  return v_n + v_system;
end;
$$;

revoke execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notification_read(text, boolean), public.mark_notifications_read() from public, anon;
grant execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notification_read(text, boolean), public.mark_notifications_read() to authenticated;
