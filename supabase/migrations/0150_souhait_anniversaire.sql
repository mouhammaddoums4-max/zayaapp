-- 0150 : ZAYA souhaite son anniversaire au membre, le jour même (demande du propriétaire du 08/12/2026 :
-- « il y a un user, son anniversaire c'est aujourd'hui, pas de message de souhait »). 0126 ne prévenait que les
-- MATCHS d'un anniversaire ; ici c'est un souhait de l'équipe ZAYA, adressé à la personne elle-même.
--
-- + Ajustement UX (09/12/2026, point 1) : le partage de la date d'anniversaire est activé par défaut à l'inscription ;
--   le membre garde la possibilité de le désactiver dans ses paramètres de confidentialité.

-- ───────────── Point 1 : partage d'anniversaire activé par défaut (opt-out conservé)
alter table public.profiles alter column birthday_sharing_enabled set default true;

-- ───────────── Nouveau type de notification : le souhait de ZAYA
alter table public.member_signals drop constraint if exists member_signals_kind_check;
alter table public.member_signals add constraint member_signals_kind_check
  check (kind in ('like', 'match', 'message', 'photo', 'premium', 'profile', 'visit', 'wallet',
                  'verification', 'flower', 'call', 'call_update', 'birthday', 'birthday_wish'));

alter table public.member_notifications drop constraint if exists member_notifications_kind_check;
alter table public.member_notifications add constraint member_notifications_kind_check
  check (kind in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call',
                  'birthday', 'birthday_wish'));

-- Le routage signal → notification doit laisser passer 'birthday_wish' (repris de 0126 avec le type ajouté).
create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call',
                      'birthday', 'birthday_wish')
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

-- Préférence push : le souhait d'anniversaire est activé par défaut, comme les autres anniversaires.
update public.member_notification_preferences
   set categories = categories || '{"birthday_wish": true}'::jsonb
 where not (categories ? 'birthday_wish');

-- ───────────── Idempotence : un seul souhait par membre et par année
create table public.birthday_self_wishes (
  user_id uuid not null references public.profiles (id) on delete cascade,
  wished_on date not null,
  delivered_at timestamptz not null default now(),
  primary key (user_id, wished_on)
);
alter table public.birthday_self_wishes enable row level security;
revoke all on public.birthday_self_wishes from public, anon, authenticated;

-- Tâche quotidienne : souhaiter l'anniversaire aux membres actifs concernés (jamais deux fois le même jour).
create function public.birthday_self_wishes_tick(p_on date default current_date) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid;
  v_count int := 0;
begin
  if p_on is null then raise exception 'INVALID_BIRTHDAY_DATE'; end if;
  for v_user in
    select p.id from public.profiles p
    where p.status = 'active' and p.birth_date is not null
      and extract(month from p.birth_date) = extract(month from p_on)
      and extract(day from p.birth_date) = extract(day from p_on)
      and not exists (select 1 from public.birthday_self_wishes w where w.user_id = p.id and w.wished_on = p_on)
  loop
    insert into public.birthday_self_wishes (user_id, wished_on) values (v_user, p_on) on conflict do nothing;
    perform public.signal_member_event(v_user, 'birthday_wish', null, null);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
revoke execute on function public.birthday_self_wishes_tick(date) from public, anon, authenticated;
grant execute on function public.birthday_self_wishes_tick(date) to service_role;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    execute 'create extension if not exists pg_cron';
    execute $q$select cron.schedule('zaya-souhaits-anniversaire', '5 9 * * *',
      'select public.birthday_self_wishes_tick(current_date)')$q$;
  end if;
end $$;
