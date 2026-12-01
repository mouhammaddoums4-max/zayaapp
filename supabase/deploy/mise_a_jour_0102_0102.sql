-- ZAYA — MISE À JOUR : migration 0102 (recherche des utilisateurs par numéro et validation groupée des photos).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.admin_permissions()') is null or to_regprocedure('public.admin_moderate_photo(uuid,moderation_status,text)') is null then raise exception 'Les migrations 0101 (sécurité de la console) et 0089 (revue des photos) doivent d''abord être appliquées.'; end if;
end $zaya$;

-- ═════════════════════════════ 0102_admin_batch_photo_review.sql
do $zaya$
begin
  if to_regprocedure('public.admin_moderate_photos(uuid[],public.moderation_status,text)') is not null
    and to_regprocedure('public.admin_photo_review_groups(text,integer)') is not null
    and position('u.phone' in pg_get_functiondef('public.admin_list_users(text,text,integer,integer)'::regprocedure)) > 0 then
    raise notice '0102_admin_batch_photo_review : déjà présente, ignorée';
  else
    execute $m0102$
-- Revue atomique de plusieurs photos depuis la console admin.
-- La liste est limitée à la file pending et chaque décision est auditée par admin_moderate_photo.

create or replace function public.admin_moderate_photos(
  p_photos uuid[], p_status public.moderation_status, p_reason text default null
) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_photo uuid;
  v_count integer := 0;
  v_requested integer := coalesce(cardinality(p_photos), 0);
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_status is null or p_status not in ('approved', 'rejected') then raise exception 'INVALID_STATUS'; end if;
  if v_requested < 1 or v_requested > 200 or array_position(p_photos, null) is not null then
    raise exception 'INVALID_PHOTO_SELECTION';
  end if;
  if (select count(distinct photo_id) from unnest(p_photos) as selected(photo_id)) <> v_requested then
    raise exception 'DUPLICATE_PHOTO';
  end if;
  if p_status = 'rejected' and coalesce(char_length(btrim(p_reason)), 0) not between 3 and 500 then
    raise exception 'REASON_REQUIRED';
  end if;
  if exists (
    select 1
    from unnest(p_photos) as selected(photo_id)
    left join public.profile_photos ph on ph.id = selected.photo_id
    where ph.id is null or ph.moderation <> 'pending'
  ) then
    raise exception 'PHOTO_NOT_PENDING';
  end if;

  foreach v_photo in array p_photos loop
    perform public.admin_moderate_photo(v_photo, p_status, p_reason);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
revoke execute on function public.admin_moderate_photos(uuid[], public.moderation_status, text) from public, anon;
grant execute on function public.admin_moderate_photos(uuid[], public.moderation_status, text) to authenticated;

-- Permet de retrouver un membre par numéro depuis la page Utilisateurs sans exposer son numéro.
create or replace function public.admin_list_users(
  p_query text default null, p_status text default null, p_limit integer default 50, p_offset integer default 0
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_query text := nullif(btrim(p_query), '');
  v_digits text := regexp_replace(coalesce(p_query, ''), '[^0-9]', '', 'g');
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
      left join auth.users u on u.id = p.id
      where (p_status is null or p.status::text = p_status)
        and (v_query is null
          or p.display_name ilike '%' || replace(replace(v_query, '%', '\%'), '_', '\_') || '%'
          or p.id::text = v_query
          or (v_digits <> '' and regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g') like '%' || v_digits || '%'))
      order by p.created_at desc
      limit greatest(1, least(coalesce(p_limit, 50), 100))
      offset greatest(coalesce(p_offset, 0), 0)
    ) x
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.admin_list_users(text, text, integer, integer) from public, anon;
grant execute on function public.admin_list_users(text, text, integer, integer) to authenticated;

create or replace function public.admin_photo_review_groups(p_query text default null, p_limit integer default 100)
returns table (
  user_id uuid,
  display_name text,
  phone_hint text,
  pending_count integer,
  first_submitted_at timestamptz,
  photos jsonb
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_query text := nullif(btrim(p_query), '');
  v_digits text := regexp_replace(coalesce(p_query, ''), '[^0-9]', '', 'g');
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if v_query is not null and char_length(v_query) > 80 then raise exception 'QUERY_TOO_LONG'; end if;
  return query
    select p.id, p.display_name,
      case when u.phone is null then null else '••••••' || right(regexp_replace(u.phone, '[^0-9]', '', 'g'), 3) end,
      count(ph.id)::integer,
      min(ph.created_at),
      jsonb_agg(jsonb_build_object(
        'photo_id', ph.id,
        'storage_path', ph.storage_path,
        'created_at', ph.created_at
      ) order by ph.created_at, ph.id)
    from public.profile_photos ph
    join public.profiles p on p.id = ph.user_id
    join auth.users u on u.id = p.id
    where ph.moderation = 'pending'
      and (v_query is null
        or p.display_name ilike '%' || replace(replace(v_query, '%', '\%'), '_', '\_') || '%'
        or p.id::text = v_query
        or (v_digits <> '' and regexp_replace(coalesce(u.phone, ''), '[^0-9]', '', 'g') like '%' || v_digits || '%'))
    group by p.id, p.display_name, u.phone
    order by min(ph.created_at), p.id
    limit greatest(1, least(coalesce(p_limit, 100), 200));
end;
$$;
revoke execute on function public.admin_photo_review_groups(text, integer) from public, anon;
grant execute on function public.admin_photo_review_groups(text, integer) to authenticated;
$m0102$;
    raise notice '0102_admin_batch_photo_review : appliquée';
  end if;
end $zaya$;

commit;
