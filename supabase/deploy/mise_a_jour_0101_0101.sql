-- ZAYA — MISE À JOUR : migration 0101 (sécurité de la console admin, utilisateurs, signalements, personnel, annonces, paiements et audit).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.staff_roles') is null or to_regclass('public.audit_log') is null then raise exception 'Le schéma d’administration initial doit d’abord être appliqué.'; end if;
  if to_regclass('public.ad_campaigns') is null or to_regclass('public.transactions') is null then raise exception 'Les migrations des annonces et paiements doivent d’abord être appliquées.'; end if;
end $zaya$;

-- ═════════════════════════════ 0101_admin_console_security.sql
do $zaya$
begin
  if to_regprocedure('public.admin_permissions()') is not null
    and to_regprocedure('public.admin_set_staff_role(uuid,public.staff_role,boolean,text)') is not null
    and to_regprocedure('public.admin_list_transactions(text,integer,integer)') is not null then
    raise notice '0101_admin_console_security : déjà présente, ignorée';
  else
    execute $m0101$
-- Console d'administration : périmètres serveur, utilisateurs, signalements,
-- rôles du personnel, annonces, paiements et journal d'audit.
-- Toute écriture privilégiée passe par une fonction qui contrôle auth.uid() et le rôle.

create or replace function public.admin_permissions() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  return jsonb_build_object(
    'photos', public.can_moderate_profile_photos(),
    'events', public.can_manage_events(),
    'notifications', public.can_manage_system_notifications(),
    'settings', public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]),
    'users', public.auth_is_staff(array['super_admin', 'admin', 'support']::public.staff_role[]),
    'manage_users', public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]),
    'reports', public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]),
    'staff', public.auth_is_staff(array['super_admin']::public.staff_role[]),
    'ads', public.auth_is_staff(array['super_admin', 'admin', 'ads']::public.staff_role[]),
    'payments', public.auth_is_staff(array['super_admin', 'admin', 'finance']::public.staff_role[]),
    'audit', public.auth_is_staff(array['super_admin', 'tech']::public.staff_role[])
  );
end;
$$;
revoke execute on function public.admin_permissions() from public, anon;
grant execute on function public.admin_permissions() to authenticated;

create or replace function public.admin_list_staff() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'user_id', s.user_id, 'email', u.email, 'display_name', p.display_name,
      'role', s.role::text, 'created_at', s.created_at
    ) order by s.role, u.email)
    from public.staff_roles s
    join auth.users u on u.id = s.user_id
    left join public.profiles p on p.id = s.user_id
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_staff() from public, anon;
grant execute on function public.admin_list_staff() to authenticated;

create or replace function public.admin_set_staff_role(
  p_user uuid, p_role public.staff_role, p_enabled boolean, p_reason text
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_changed boolean := false;
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_user is null or p_user = auth.uid() then raise exception 'CANNOT_CHANGE_OWN_ROLE'; end if;
  if p_role not in ('admin', 'moderator', 'support', 'finance', 'ads', 'tech') then
    raise exception 'ROLE_NOT_MANAGEABLE';
  end if;
  if coalesce(char_length(btrim(p_reason)), 0) not between 3 and 500 then raise exception 'REASON_REQUIRED'; end if;
  if not exists (select 1 from auth.users where id = p_user) then raise exception 'USER_NOT_FOUND'; end if;

  if p_enabled then
    insert into public.staff_roles(user_id, role) values (p_user, p_role)
      on conflict (user_id, role) do nothing;
    v_changed := found;
  else
    delete from public.staff_roles where user_id = p_user and role = p_role;
    v_changed := found;
  end if;
  if v_changed then
    perform public.write_audit(
      case when p_enabled then 'staff.role_granted' else 'staff.role_revoked' end,
      'staff_roles', p_user::text, null,
      jsonb_build_object('role', p_role::text, 'enabled', p_enabled), btrim(p_reason)
    );
  end if;
end;
$$;
revoke execute on function public.admin_set_staff_role(uuid, public.staff_role, boolean, text) from public, anon;
grant execute on function public.admin_set_staff_role(uuid, public.staff_role, boolean, text) to authenticated;

create or replace function public.admin_list_users(
  p_query text default null, p_status text default null, p_limit integer default 50, p_offset integer default 0
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_query text := nullif(btrim(p_query), '');
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'support']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_status is not null and p_status not in ('draft', 'active', 'paused', 'hidden', 'suspended', 'banned', 'deleted') then
    raise exception 'INVALID_STATUS';
  end if;
  if v_query is not null and char_length(v_query) > 80 then raise exception 'QUERY_TOO_LONG'; end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (
      select p.id, p.display_name, p.status::text as status, p.verification_status::text as verification_status,
        p.country_code, c.name as city, p.created_at, p.last_active_at,
        public.approved_photo_count(p.id) as approved_photo_count
      from public.profiles p
      left join public.cities c on c.id = p.city_id
      where (p_status is null or p.status::text = p_status)
        and (v_query is null or p.display_name ilike '%' || replace(replace(v_query, '%', '\%'), '_', '\_') || '%'
             or p.id::text = v_query)
      order by p.created_at desc
      limit greatest(1, least(coalesce(p_limit, 50), 100))
      offset greatest(coalesce(p_offset, 0), 0)
    ) x
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_users(text, text, integer, integer) from public, anon;
grant execute on function public.admin_list_users(text, text, integer, integer) to authenticated;

create or replace function public.admin_set_profile_status(p_user uuid, p_status text, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_old public.profile_status;
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_user is null or p_user = auth.uid() then raise exception 'INVALID_TARGET'; end if;
  if p_status is null or p_status not in ('active', 'suspended', 'banned') then raise exception 'INVALID_STATUS'; end if;
  if coalesce(char_length(btrim(p_reason)), 0) not between 3 and 500 then raise exception 'REASON_REQUIRED'; end if;
  select status into v_old from public.profiles where id = p_user for update;
  if not found then raise exception 'USER_NOT_FOUND'; end if;
  if v_old::text = p_status then return; end if;

  if p_status in ('suspended', 'banned') then
    insert into public.sanctions(user_id, kind, reason, starts_at, created_by)
      values (p_user, case when p_status = 'banned' then 'ban'::public.sanction_kind else 'suspension'::public.sanction_kind end,
              btrim(p_reason), now(), auth.uid());
  elsif v_old not in ('suspended', 'banned') then
    raise exception 'RESTORE_ONLY_SUSPENDED_OR_BANNED';
  end if;

  perform set_config('zaya.internal', '1', true);
  update public.profiles set status = p_status::public.profile_status where id = p_user;
  perform set_config('zaya.internal', '0', true);
  perform public.write_audit('profile.status_changed', 'profiles', p_user::text,
    jsonb_build_object('status', v_old::text), jsonb_build_object('status', p_status), btrim(p_reason));
end;
$$;
revoke execute on function public.admin_set_profile_status(uuid, text, text) from public, anon;
grant execute on function public.admin_set_profile_status(uuid, text, text) to authenticated;

create or replace function public.admin_list_reports(p_status text default 'open', p_limit integer default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_status is not null and p_status not in ('open', 'in_review', 'resolved', 'dismissed', 'all') then
    raise exception 'INVALID_STATUS';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.priority_rank, x.created_at)
    from (
      select r.id, r.reporter, rp.display_name as reporter_name, r.reported_user, tp.display_name as reported_name,
        r.context, r.reason, r.details, r.match_id, r.priority::text as priority, r.status::text as status,
        r.assigned_to, r.resolution, r.created_at, r.resolved_at,
        case r.priority when 'critical' then 1 when 'high' then 2 when 'normal' then 3 else 4 end as priority_rank
      from public.reports r
      join public.profiles rp on rp.id = r.reporter
      join public.profiles tp on tp.id = r.reported_user
      where p_status = 'all' or r.status::text = coalesce(p_status, 'open')
      order by case r.priority when 'critical' then 1 when 'high' then 2 when 'normal' then 3 else 4 end, r.created_at
      limit greatest(1, least(coalesce(p_limit, 100), 200))
    ) x
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_reports(text, integer) from public, anon;
grant execute on function public.admin_list_reports(text, integer) to authenticated;

create or replace function public.admin_update_report(p_report uuid, p_status text, p_resolution text) returns void
language plpgsql security definer set search_path = public as $$
declare v_old public.report_status;
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_report is null then raise exception 'REPORT_NOT_FOUND'; end if;
  if p_status is null or p_status not in ('in_review', 'resolved', 'dismissed') then raise exception 'INVALID_STATUS'; end if;
  if coalesce(char_length(btrim(p_resolution)), 0) not between 3 and 1000 then raise exception 'RESOLUTION_REQUIRED'; end if;
  select status into v_old from public.reports where id = p_report for update;
  if not found then raise exception 'REPORT_NOT_FOUND'; end if;
  update public.reports set status = p_status::public.report_status,
    assigned_to = case when p_status = 'in_review' then auth.uid() else coalesce(assigned_to, auth.uid()) end,
    resolution = btrim(p_resolution), resolved_at = case when p_status in ('resolved', 'dismissed') then now() else null end
    where id = p_report;
  perform public.write_audit('report.reviewed', 'reports', p_report::text,
    jsonb_build_object('status', v_old::text), jsonb_build_object('status', p_status), btrim(p_resolution));
end;
$$;
revoke execute on function public.admin_update_report(uuid, text, text) from public, anon;
grant execute on function public.admin_update_report(uuid, text, text) to authenticated;

create or replace function public.admin_list_ad_campaigns(p_limit integer default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'ads']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (
      select c.id, c.name, c.status::text as status, c.placements, c.headline, c.body, c.cta_label,
        c.destination_url, c.starts_at, c.ends_at, c.budget_gnf, c.amount_paid_gnf, c.payment_status,
        c.created_at, a.name as advertiser,
        count(e.id) filter (where e.kind = 'impression')::bigint as impressions,
        count(e.id) filter (where e.kind = 'click')::bigint as clicks
      from public.ad_campaigns c
      join public.advertisers a on a.id = c.advertiser_id
      left join public.ad_events e on e.campaign_id = c.id
      group by c.id, a.name
      order by c.created_at desc limit greatest(1, least(coalesce(p_limit, 100), 200))
    ) x
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_ad_campaigns(integer) from public, anon;
grant execute on function public.admin_list_ad_campaigns(integer) to authenticated;

create or replace function public.admin_list_transactions(
  p_status text default null, p_limit integer default 100, p_offset integer default 0
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'finance']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_status is not null and p_status not in ('pending', 'processing', 'confirmed', 'failed', 'cancelled', 'refunded', 'partially_refunded', 'disputed') then
    raise exception 'INVALID_STATUS';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (
      select t.id, t.reference, t.user_id, p.display_name, t.service, t.order_ref, t.amount, t.currency,
        t.method, t.provider, t.status::text as status, t.fees, t.net_amount, t.created_at, t.confirmed_at
      from public.transactions t join public.profiles p on p.id = t.user_id
      where p_status is null or t.status::text = p_status
      order by t.created_at desc
      limit greatest(1, least(coalesce(p_limit, 100), 200)) offset greatest(coalesce(p_offset, 0), 0)
    ) x
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_transactions(text, integer, integer) from public, anon;
grant execute on function public.admin_list_transactions(text, integer, integer) to authenticated;

create or replace function public.admin_payment_overview() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'finance']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  return (
    select jsonb_build_object(
      'count_total', count(*),
      'count_pending', count(*) filter (where status in ('pending', 'processing')),
      'count_confirmed', count(*) filter (where status = 'confirmed'),
      'count_failed', count(*) filter (where status in ('failed', 'cancelled', 'disputed')),
      'amount_confirmed', coalesce(sum(amount) filter (where status = 'confirmed'), 0),
      'currency', 'GNF'
    ) from public.transactions
  );
end;
$$;
revoke execute on function public.admin_payment_overview() from public, anon;
grant execute on function public.admin_payment_overview() to authenticated;

create or replace function public.admin_list_audit(p_limit integer default 100, p_before bigint default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'tech']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.id desc)
    from (
      select id, actor, action, entity, entity_id, reason, created_at
      from public.audit_log where p_before is null or id < p_before
      order by id desc limit greatest(1, least(coalesce(p_limit, 100), 200))
    ) x
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_audit(integer, bigint) from public, anon;
grant execute on function public.admin_list_audit(integer, bigint) to authenticated;
$m0101$;
    raise notice '0101_admin_console_security : appliquée';
  end if;
end $zaya$;

commit;
