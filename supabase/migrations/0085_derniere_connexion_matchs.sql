-- Dernière connexion réservée aux matchs avec consentement réciproque.
-- La politique 0070 reste applicable : les deux membres doivent avoir activé « Afficher mon activité ».
create function public.my_match_last_seen(p_user_ids uuid[])
returns table (user_id uuid, last_active_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if coalesce(cardinality(p_user_ids), 0) > 200 then raise exception 'TOO_MANY_PROFILES'; end if;
  if coalesce(cardinality(p_user_ids), 0) = 0 then return; end if;

  return query
  select other.id, other.last_active_at
  from public.matches m
  join public.profiles other on other.id = case when m.user_a = v_me then m.user_b else m.user_a end
  join public.profiles me on me.id = v_me
  where v_me in (m.user_a, m.user_b)
    and m.ended_at is null
    and other.id = any(p_user_ids)
    and other.status = 'active'
    and other.show_online
    and me.show_online
    and not public.blocked_between(m.user_a, m.user_b);
end;
$$;

revoke execute on function public.my_match_last_seen(uuid[]) from public, anon;
grant execute on function public.my_match_last_seen(uuid[]) to authenticated;
