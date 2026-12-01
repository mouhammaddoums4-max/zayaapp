-- Enregistre les compliments comme une activite distincte des likes.
-- Un compliment envoye apres la creation du like doit aussi notifier le destinataire.

alter table public.member_signals drop constraint if exists member_signals_kind_check;
alter table public.member_signals add constraint member_signals_kind_check
  check (kind in ('like', 'match', 'message', 'photo', 'premium', 'profile', 'visit', 'wallet', 'verification', 'flower'));

alter table public.member_notifications drop constraint if exists member_notifications_kind_check;
alter table public.member_notifications add constraint member_notifications_kind_check
  check (kind in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower'));

create or replace function public.signal_flower_after_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.is_flower is distinct from true and new.is_flower is true then
    perform public.signal_member_event(new.to_user, 'flower', new.from_user, new.id);
  end if;
  return null;
end;
$$;
revoke execute on function public.signal_flower_after_update() from public, anon, authenticated;

drop trigger if exists interests_flower_signal on public.interests;
create trigger interests_flower_signal
  after update of is_flower on public.interests
  for each row when (old.is_flower is distinct from new.is_flower)
  execute function public.signal_flower_after_update();

create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower')
     or not exists (select 1 from public.profiles where id = new.user_id) then
    return null;
  end if;
  update public.member_notifications set count = count + 1, updated_at = now()
  where id = (
    select n.id from public.member_notifications n
    where n.user_id = new.user_id and n.kind = new.kind and n.read_at is null
      and n.actor_id is not distinct from new.actor_id
      and n.entity_id is not distinct from new.entity_id
      and n.updated_at > now() - make_interval(hours => public.cfg_int('notifications_group_hours', 12))
    order by n.updated_at desc limit 1
  );
  if not found then
    insert into public.member_notifications (user_id, kind, actor_id, entity_id)
      values (new.user_id, new.kind, new.actor_id, new.entity_id);
  end if;
  delete from public.member_notifications
  where user_id = new.user_id
    and updated_at < now() - make_interval(days => public.cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;

create or replace function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id, 'kind', n.kind, 'count', n.count, 'at', n.updated_at, 'read', n.read_at is not null,
           'entity_id', n.entity_id,
           'source_name', case
             when n.kind in ('message', 'match') and exists (
               select 1 from public.matches m
               where m.id = n.entity_id and m.ended_at is null
                 and auth.uid() in (m.user_a, m.user_b)
                 and n.actor_id in (m.user_a, m.user_b)
                 and not public.blocked_between(m.user_a, m.user_b)
             ) then (select p.display_name from public.profiles p where p.id = n.actor_id and p.status = 'active')
             when n.kind = 'flower' and exists (
               select 1 from public.interests i
               join public.profiles p on p.id = i.from_user
               where i.id = n.entity_id and i.to_user = auth.uid() and i.from_user = n.actor_id
                 and i.is_flower and p.status = 'active' and not public.blocked_between(i.from_user, i.to_user)
             ) then (select p.display_name from public.profiles p where p.id = n.actor_id and p.status = 'active')
             else null end)
         order by n.updated_at desc), '[]'::jsonb)
  from (select * from public.member_notifications where user_id = auth.uid()
        order by updated_at desc limit greatest(1, least(coalesce(p_limit, 50), 200))) n;
$$;
revoke execute on function public.my_notifications(int) from public, anon;
grant execute on function public.my_notifications(int) to authenticated;

-- Rattrape les compliments récents créés avant l'installation du déclencheur.
do $$
declare v_flower record;
begin
  for v_flower in
    select i.id, i.to_user, i.from_user
    from public.interests i
    join public.profiles sender on sender.id = i.from_user and sender.status = 'active'
    join public.profiles recipient on recipient.id = i.to_user and recipient.status = 'active'
    where i.is_flower and i.status in ('pending', 'accepted')
      and coalesce(i.flower_at, i.created_at) >= now() - interval '60 days'
      -- Le rattrapage ne notifie que le compliment signalé par la propriétaire de l'application.
      -- Les nouveaux compliments sont ensuite tous pris en charge par le déclencheur ci-dessus.
      and exists (
        select 1 from auth.users sender_auth
        where sender_auth.id = i.from_user
          and right(regexp_replace(coalesce(sender_auth.phone, ''), '[^0-9]', '', 'g'), 9) = '620000001'
      )
      and exists (
        select 1 from auth.users recipient_auth
        where recipient_auth.id = i.to_user
          and right(regexp_replace(coalesce(recipient_auth.phone, ''), '[^0-9]', '', 'g'), 9) = '620000002'
      )
      and not public.blocked_between(i.from_user, i.to_user)
      and not exists (
        select 1 from public.member_notifications n
        where n.user_id = i.to_user and n.kind = 'flower' and n.entity_id = i.id
      )
  loop
    perform public.signal_member_event(v_flower.to_user, 'flower', v_flower.from_user, v_flower.id);
  end loop;
end;
$$;
