-- Corrige la valeur d'enum utilisée par la liste des personnes ayant visité le profil.
-- La valeur valide est `approved` (et non `verified`).

create or replace function public.my_profile_visitors(p_limit int default 50)
returns table (
  id uuid,
  display_name text,
  age int,
  city text,
  is_verified boolean,
  is_premium boolean,
  photo_path text,
  viewed_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_premium(auth.uid()) then raise exception 'PREMIUM_REQUIRED'; end if;

  return query
    select p.id,
           p.display_name,
           public.age_of(p.birth_date),
           c.name,
           p.verification_status = 'approved',
           public.is_premium(p.id),
           (select ph.storage_path
            from public.profile_photos ph
            where ph.user_id = p.id and ph.moderation = 'approved' and ph.visibility = 'public'
            order by ph.position limit 1),
           latest.viewed_at
    from (
      select distinct on (v.viewer) v.viewer, v.viewed_at
      from public.profile_views v
      join public.profiles visitor on visitor.id = v.viewer
      where v.viewed = auth.uid()
        and not v.discreet
        and not visitor.discreet_browsing
        and v.viewed_at >= now() - interval '30 days'
        and public.is_discoverable(v.viewer)
        and not public.blocked_between(v.viewer, auth.uid())
      order by v.viewer, v.viewed_at desc
    ) latest
    join public.profiles p on p.id = latest.viewer
    left join public.cities c on c.id = p.city_id
    order by latest.viewed_at desc
    limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

revoke execute on function public.my_profile_visitors(int) from public, anon;
grant execute on function public.my_profile_visitors(int) to authenticated;
