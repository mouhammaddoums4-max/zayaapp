-- Affiche les numéros uniquement pour les membres actifs ayant explicitement accepté le marketing SMS.
-- Chaque consultation est inscrite au journal d'audit ; le support n'a pas accès aux numéros complets.

create or replace function public.admin_marketing_contacts(
  p_query text default null,
  p_limit integer default 100,
  p_offset integer default 0
) returns table(user_id uuid, display_name text, phone text, consented_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_query text := nullif(btrim(p_query), '');
  v_limit integer := greatest(1, least(coalesce(p_limit, 100), 200));
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_count integer;
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if v_query is not null and char_length(v_query) > 80 then raise exception 'QUERY_TOO_LONG'; end if;

  with latest_consent as (
    select distinct on (c.user_id) c.user_id, c.granted, c.created_at
    from public.consents c
    where c.kind = 'marketing'
    order by c.user_id, c.created_at desc, c.id desc
  )
  select count(*)::integer into v_count
  from latest_consent consent
  join public.profiles p on p.id = consent.user_id and p.status = 'active'
  join auth.users u on u.id = p.id
  where consent.granted and nullif(btrim(u.phone), '') is not null
    and (v_query is null or p.display_name ilike '%' || replace(replace(v_query, '%', '\%'), '_', '\_') || '%');

  perform public.write_audit(
    'marketing.contacts_viewed', 'auth.users', null, null,
    jsonb_build_object('eligible_count', v_count, 'limit', v_limit, 'offset', v_offset),
    'Consultation admin des numéros avec consentement marketing explicite'
  );

  return query
    with latest_consent as (
      select distinct on (c.user_id) c.user_id, c.granted, c.created_at
      from public.consents c
      where c.kind = 'marketing'
      order by c.user_id, c.created_at desc, c.id desc
    )
    select p.id, p.display_name, u.phone, consent.created_at
    from latest_consent consent
    join public.profiles p on p.id = consent.user_id and p.status = 'active'
    join auth.users u on u.id = p.id
    where consent.granted and nullif(btrim(u.phone), '') is not null
      and (v_query is null or p.display_name ilike '%' || replace(replace(v_query, '%', '\%'), '_', '\_') || '%')
    order by p.display_name, p.id
    limit v_limit offset v_offset;
end;
$$;
revoke execute on function public.admin_marketing_contacts(text, integer, integer) from public, anon;
grant execute on function public.admin_marketing_contacts(text, integer, integer) to authenticated;
