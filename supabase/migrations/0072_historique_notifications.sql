-- 0072 : historique des notifications (demande du propriétaire, 26/11/2026).
-- Les signaux instantanés (0055) sont effacés au bout d'un jour : l'historique vit dans sa propre table, alimentée
-- par le serveur à chaque signal utile. Les événements du même type encore non lus sont regroupés (« 3 nouveaux
-- messages ») ; aucun nom ni contenu privé n'est conservé, seulement le type, le nombre et la date.

insert into app_config (key, value, description, is_public) values
  ('notifications_keep_days', '60', 'Durée de conservation de l''historique des notifications (jours)', false),
  ('notifications_group_hours', '12', 'Regrouper les notifications non lues du même type pendant ce nombre d''heures', false)
on conflict (key) do nothing;

create table public.member_notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('like', 'match', 'message', 'visit', 'premium')),
  count int not null default 1 check (count > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  read_at timestamptz
);
create index member_notifications_user_idx on public.member_notifications (user_id, updated_at desc);
alter table public.member_notifications enable row level security;
create policy member_notifications_own on public.member_notifications for select to authenticated
  using (user_id = auth.uid());
revoke all on public.member_notifications from anon, authenticated;
grant select on public.member_notifications to authenticated;

-- Chaque signal utile alimente l'historique (regroupement des non-lus récents du même type ; ménage des anciens).
create function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium')
     or not exists (select 1 from profiles where id = new.user_id) then
    return null;
  end if;
  update member_notifications set count = count + 1, updated_at = now()
  where id = (select id from member_notifications
              where user_id = new.user_id and kind = new.kind and read_at is null
                and updated_at > now() - make_interval(hours => cfg_int('notifications_group_hours', 12))
              order by updated_at desc limit 1);
  if not found then
    insert into member_notifications (user_id, kind) values (new.user_id, new.kind);
  end if;
  delete from member_notifications
  where user_id = new.user_id and updated_at < now() - make_interval(days => cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;

create trigger member_signals_history after insert on public.member_signals
  for each row execute function public.notification_from_signal();

-- Historique du membre connecté, du plus récent au plus ancien.
create function public.my_notifications(p_limit int default 50) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', n.id, 'kind', n.kind, 'count', n.count, 'at', n.updated_at, 'read', n.read_at is not null)
         order by n.updated_at desc), '[]'::jsonb)
  from (select * from member_notifications where user_id = auth.uid()
        order by updated_at desc limit greatest(1, least(coalesce(p_limit, 50), 200))) n;
$$;

create function public.unread_notifications_count() returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(count), 0)::int from member_notifications where user_id = auth.uid() and read_at is null;
$$;

-- Ouverture de l'écran : tout est marqué comme lu.
create function public.mark_notifications_read() returns int
language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  update member_notifications set read_at = now() where user_id = auth.uid() and read_at is null;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notifications_read() from public, anon;
grant execute on function public.my_notifications(int), public.unread_notifications_count(),
  public.mark_notifications_read() to authenticated;
