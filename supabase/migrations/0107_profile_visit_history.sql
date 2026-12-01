-- Les fiches ouvertes depuis les Likes, Explorer, Destiny et Messages sont aussi des visites.
-- Limite les doublons d'un même membre sur le même profil pendant 15 minutes.

create or replace function public.record_profile_view(p_target uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or p_target is null or auth.uid() = p_target
     or public.blocked_between(auth.uid(), p_target) then
    return;
  end if;
  if exists (
    select 1 from public.profile_views v
    where v.viewer = auth.uid() and v.viewed = p_target
      and v.viewed_at >= now() - interval '15 minutes'
  ) then
    return;
  end if;
  insert into public.profile_views (viewer, viewed, discreet)
    select auth.uid(), p_target, p.discreet_browsing
    from public.profiles p where p.id = auth.uid();
end;
$$;
revoke execute on function public.record_profile_view(uuid) from public, anon;
grant execute on function public.record_profile_view(uuid) to authenticated;
