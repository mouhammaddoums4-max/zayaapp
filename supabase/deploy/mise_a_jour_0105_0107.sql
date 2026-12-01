-- ZAYA — MISE À JOUR : migrations 0105 a 0107 (notifications de compliments, contacts marketing consentis, historique des visites).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.member_signals') is null or to_regclass('public.member_notifications') is null or to_regprocedure('public.signal_member_event(uuid,text,uuid,uuid)') is null then raise exception 'Les migrations 0080, 0072 et 0093 (signaux et historique des notifications) doivent d''abord etre appliquees.'; end if;
  if to_regclass('public.consents') is null or to_regprocedure('public.write_audit(text,text,text,jsonb,jsonb,text)') is null or to_regprocedure('public.admin_permissions()') is null then raise exception 'Le schema des consentements et la migration 0101 (securite admin) doivent d''abord etre appliques.'; end if;
  if to_regprocedure('public.record_profile_view(uuid)') is null or to_regclass('public.profile_views') is null then raise exception 'Le schema des visites de profil doit d''abord etre applique.'; end if;
end $zaya$;

-- ═════════════════════════════ 0105_compliment_notifications.sql
do $zaya$
begin
  if to_regprocedure('public.signal_flower_after_update()') is not null then
    raise notice '0105_compliment_notifications : déjà présente, ignorée';
  else
    execute $m0105$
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
$m0105$;
    raise notice '0105_compliment_notifications : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0106_admin_marketing_contacts.sql
do $zaya$
begin
  if to_regprocedure('public.admin_marketing_contacts(text,integer,integer)') is not null then
    raise notice '0106_admin_marketing_contacts : déjà présente, ignorée';
  else
    execute $m0106$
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
$m0106$;
    raise notice '0106_admin_marketing_contacts : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0107_profile_visit_history.sql
do $zaya$
begin
  if position('15 minutes' in pg_get_functiondef('public.record_profile_view(uuid)'::regprocedure)) > 0 then
    raise notice '0107_profile_visit_history : déjà présente, ignorée';
  else
    execute $m0107$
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
$m0107$;
    raise notice '0107_profile_visit_history : appliquée';
  end if;
end $zaya$;

commit;
