-- 0153 : le message de bienvenue « sonne » et fait un badge à l'inscription.
-- Constat du propriétaire (09/12/2026) : « lors de l'inscription la notification de bienvenue sonne pas,
-- y'a pas de badge sur la messagerie ». Cause : la bienvenue n'était qu'une entrée système globale (0111),
-- sans aucun member_signals — or seul member_signals déclenche le push (0061). On ajoute donc un signal
-- personnel 'welcome' émis une seule fois quand le compte devient actif : push sonore (push-dispatch) + badge
-- dans le centre de notifications. La conversation ZAYA côté application (badge Messages) lit cette notification.

-- ───────────── Nouveau type de notification : la bienvenue personnelle
alter table public.member_signals drop constraint if exists member_signals_kind_check;
alter table public.member_signals add constraint member_signals_kind_check
  check (kind in ('like', 'match', 'message', 'photo', 'premium', 'profile', 'visit', 'wallet',
                  'verification', 'flower', 'call', 'call_update', 'birthday', 'birthday_wish', 'welcome'));

alter table public.member_notifications drop constraint if exists member_notifications_kind_check;
alter table public.member_notifications add constraint member_notifications_kind_check
  check (kind in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call',
                  'birthday', 'birthday_wish', 'welcome'));

-- Le routage signal → notification doit laisser passer 'welcome' (repris de 0150 avec le type ajouté).
create or replace function public.notification_from_signal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind not in ('like', 'match', 'message', 'visit', 'premium', 'verification', 'flower', 'call',
                      'birthday', 'birthday_wish', 'welcome')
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

-- Préférence push : la bienvenue est activée par défaut (sinon push-dispatch la supprimerait).
update public.member_notification_preferences
   set categories = categories || '{"welcome": true}'::jsonb
 where not (categories ? 'welcome');

-- ───────────── Émission du signal de bienvenue, une seule fois, à l'activation du compte
alter table public.profiles add column if not exists welcomed_at timestamptz;

-- Reprise de complete_onboarding (0139) + émission du signal de bienvenue après activation.
create or replace function public.complete_onboarding() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me public.profiles;
  v_missing text[] := '{}';
  v_kind text;
begin
  select * into v_me from public.profiles where id = auth.uid();
  if not found then raise exception 'PROFILE_NOT_FOUND'; end if;
  if v_me.status <> 'draft' then return jsonb_build_object('status', v_me.status); end if;

  if v_me.display_name is null then v_missing := v_missing || 'display_name'; end if;
  if v_me.birth_date is null then v_missing := v_missing || 'birth_date'; end if;
  if v_me.gender is null then v_missing := v_missing || 'gender'; end if;
  if v_me.seeking_gender is null then v_missing := v_missing || 'seeking_gender'; end if;
  if v_me.country_code is null then v_missing := v_missing || 'country_code'; end if;
  if v_me.city_id is null then v_missing := v_missing || 'city_id'; end if;
  foreach v_kind in array array['tos', 'privacy', 'community'] loop
    if not coalesce((select c.granted from public.consents c where c.user_id = v_me.id and c.kind = v_kind
                     order by c.created_at desc, c.id desc limit 1), false) then
      v_missing := v_missing || ('consent_' || v_kind);
    end if;
  end loop;
  if not exists (select 1 from auth.users u where u.id = v_me.id and u.phone_confirmed_at is not null) then
    v_missing := v_missing || 'phone_verification';
  end if;
  if array_length(v_missing, 1) > 0 then
    return jsonb_build_object('status', 'incomplete', 'missing', to_jsonb(v_missing));
  end if;

  perform set_config('zaya.internal', '1', true);
  update public.profiles
     set status = 'active', verification_status = 'pending', is_phone_verified = true
   where id = v_me.id;
  perform set_config('zaya.internal', '0', true);
  insert into public.discovery_preferences (user_id) values (v_me.id) on conflict do nothing;

  -- Bienvenue personnelle : une seule fois par compte (push + badge). Ne bloque jamais l'inscription.
  if v_me.welcomed_at is null then
    update public.profiles set welcomed_at = now() where id = v_me.id and welcomed_at is null;
    begin
      perform public.signal_member_event(v_me.id, 'welcome', null, null);
    exception when others then
      -- Une panne de notification ne doit pas empêcher l'ouverture du compte.
      null;
    end;
  end if;

  return jsonb_build_object('status', 'active', 'verification_pending', true);
end;
$$;
