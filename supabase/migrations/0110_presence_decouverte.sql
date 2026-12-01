-- Présence dans « Pour toi » : ne renvoyer que les identifiants des profils déjà
-- éligibles à la découverte, actifs récemment, et visibles selon le réglage show_online.
create function public.my_online_discovery_profiles()
returns setof uuid
language sql stable security definer set search_path = public as $$
  select candidate.id
  from public.discovery_feed(50) feed
  join public.profiles me on me.id = auth.uid()
  join public.profiles candidate on candidate.id = feed.id
  where me.show_online
    and candidate.show_online
    and candidate.last_active_at > now() - make_interval(mins => public.cfg_int('online_window_minutes', 5))
  order by candidate.last_active_at desc
  limit 50;
$$;

revoke execute on function public.my_online_discovery_profiles() from public, anon;
grant execute on function public.my_online_discovery_profiles() to authenticated;
