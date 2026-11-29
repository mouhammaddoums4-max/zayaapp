-- ZAYA — MISE À JOUR : migration 0093 (notification lors de la validation du profil).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.member_signals') is null then raise exception 'La mise à jour 0055 (signaux instantanés) doit d''abord être appliquée.'; end if;
  if to_regclass('public.member_notification_preferences') is null then raise exception 'La mise à jour 0087 (préférences de notifications) doit d''abord être appliquée.'; end if;
  if to_regprocedure('public.signal_member_event(uuid,text,uuid,uuid)') is null then raise exception 'La mise à jour 0080 (notifications) doit d''abord être appliquée.'; end if;
end $zaya$;

-- ═════════════════════════════ 0093_notification_profil_verifie.sql
do $zaya$
begin
  if exists (select 1 from pg_constraint where conrelid = 'public.member_notifications'::regclass
    and conname = 'member_notifications_kind_check' and position('verification' in pg_get_constraintdef(oid)) > 0) then
    raise notice '0093_notification_profil_verifie : déjà présente, ignorée';
  else
    execute $m0093$
-- 0093 : notifier le membre lors du passage de sa vérification à « approved ».
-- Un seul signal est créé à la transition ; aucun selfie ni motif de modération n'est inclus.

alter table public.member_signals drop constraint if exists member_signals_kind_check;
alter table public.member_signals add constraint member_signals_kind_check
  check (kind in ('like', 'match', 'message', 'photo', 'premium', 'profile', 'visit', 'wallet', 'verification'));

alter table public.member_notifications drop constraint if exists member_notifications_kind_check;
alter table public.member_notifications add constraint member_notifications_kind_check
  check (kind in ('like', 'match', 'message', 'visit', 'premium', 'verification'));

alter table public.member_notification_preferences
  alter column categories set default
    '{"message":true,"match":true,"like":true,"visit":true,"premium":true,"verification":true}'::jsonb;
update public.member_notification_preferences
set categories = categories || '{"verification":true}'::jsonb
where not (categories ? 'verification');

create or replace function public.save_my_notification_preferences(p_push_enabled boolean, p_categories jsonb)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_allowed text[] := array['message','match','like','visit','premium','verification'];
  v_count int;
  v_invalid int;
  v_preferences public.member_notification_preferences;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_push_enabled is null or jsonb_typeof(p_categories) <> 'object' then
    raise exception 'INVALID_NOTIFICATION_PREFERENCES';
  end if;
  select count(*), count(*) filter (where key <> all(v_allowed) or jsonb_typeof(value) <> 'boolean')
    into v_count, v_invalid from jsonb_each(p_categories);
  if v_count <> cardinality(v_allowed) or v_invalid <> 0 or not (p_categories ?& v_allowed) then
    raise exception 'INVALID_NOTIFICATION_PREFERENCES';
  end if;
  insert into public.member_notification_preferences(user_id, push_enabled, categories, updated_at)
    values (v_me, p_push_enabled, p_categories, now())
    on conflict (user_id) do update set push_enabled = excluded.push_enabled,
      categories = excluded.categories, updated_at = excluded.updated_at;
  select * into v_preferences from public.member_notification_preferences where user_id = v_me;
  return jsonb_build_object('push_enabled', v_preferences.push_enabled, 'categories', v_preferences.categories);
end;
$$;

revoke execute on function public.save_my_notification_preferences(boolean, jsonb) from public, anon;
grant execute on function public.save_my_notification_preferences(boolean, jsonb) to authenticated;

create or replace function public.signals_after_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  case tg_table_name
    when 'interests' then
      perform signal_member_event(new.to_user, 'like', null, null);
    when 'matches' then
      perform signal_member_event(new.user_a, 'match', new.user_b, new.id);
      perform signal_member_event(new.user_b, 'match', new.user_a, new.id);
    when 'messages' then
      perform signal_member_event(
        (select case when m.user_a = new.sender_id then m.user_b else m.user_a end
         from matches m where m.id = new.match_id),
        'message', new.sender_id, new.match_id);
    when 'profile_photos' then
      perform signal_member(coalesce(new.user_id, old.user_id), 'photo');
    when 'premium_grants' then
      perform signal_member(new.user_id, 'premium');
    when 'profiles' then
      if new.verification_status = 'approved' and old.verification_status is distinct from 'approved' then
        perform signal_member_event(new.id, 'verification', null, new.id);
      else
        perform signal_member(new.id, 'profile');
      end if;
    when 'profile_views' then
      perform signal_member_event(new.viewed, 'visit', new.viewer, null);
  end case;
  return null;
end;
$$;
revoke execute on function public.signals_after_change() from public, anon, authenticated;

create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium', 'verification')
     or not exists (select 1 from profiles where id = new.user_id) then
    return null;
  end if;
  update member_notifications set count = count + 1, updated_at = now()
  where id = (
    select n.id from member_notifications n
    where n.user_id = new.user_id and n.kind = new.kind and n.read_at is null
      and n.actor_id is not distinct from new.actor_id
      and n.entity_id is not distinct from new.entity_id
      and n.updated_at > now() - make_interval(hours => cfg_int('notifications_group_hours', 12))
    order by n.updated_at desc limit 1
  );
  if not found then
    insert into member_notifications (user_id, kind, actor_id, entity_id)
      values (new.user_id, new.kind, new.actor_id, new.entity_id);
  end if;
  delete from member_notifications
  where user_id = new.user_id and updated_at < now() - make_interval(days => cfg_int('notifications_keep_days', 60));
  return null;
end;
$$;
revoke execute on function public.notification_from_signal() from public, anon, authenticated;
$m0093$;
    raise notice '0093_notification_profil_verifie : appliquée';
  end if;
end $zaya$;

commit;
