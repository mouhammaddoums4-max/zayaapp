-- ZAYA — MISE À JOUR : migration 0099 (controle de presence automatique a l’inscription, photos toujours moderees).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.complete_onboarding()') is null or to_regprocedure('public.admin_decide_verification(uuid,verification_status,text)') is null then raise exception 'Le socle des profils et de la verification doit d''abord etre applique.'; end if;
end $zaya$;

-- ═════════════════════════════ 0099_presence_check_required_signup.sql
do $zaya$
begin
  if to_regprocedure('public.complete_presence_check()') is not null
    and exists (select 1 from information_schema.columns where table_schema = 'public'
      and table_name = 'profiles' and column_name = 'presence_checked_at')
    and position('update profile_photos set moderation' in lower(pg_get_functiondef('public.admin_decide_verification(uuid,verification_status,text)'::regprocedure))) = 0
    and (select count(*) from pg_trigger where not tgisinternal and tgname like 'preview_guard_%') >= 11 then
    raise notice '0099_presence_check_required_signup : déjà présente, ignorée';
  else
    execute $m0099$
-- 0099 : contrôle de présence immédiat à l'inscription, avec modération des photos indépendante.
-- La détection ML Kit reste sur le téléphone : aucune vidéo, mesure faciale ou photo de selfie n'est conservée.
-- Ce contrôle ne confirme pas l'identité civile et n'est pas une certification anti-usurpation.

alter table public.profiles add column if not exists presence_checked_at timestamptz;
update public.profiles p
   set presence_checked_at = coalesce((
     select r.decided_at from public.verification_requests r
      where r.user_id = p.id and r.status = 'approved'
      order by r.decided_at desc nulls last, r.created_at desc limit 1
   ), p.updated_at, p.created_at)
 where p.verification_status = 'approved' and p.presence_checked_at is null;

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
     set status = 'draft', verification_status = 'pending', is_phone_verified = true
   where id = v_me.id;
  perform set_config('zaya.internal', '0', true);
  insert into public.discovery_preferences (user_id) values (v_me.id) on conflict do nothing;
  return jsonb_build_object('status', 'presence_check_required');
end;
$$;

create or replace function public.complete_presence_check() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_status public.profile_status;
  v_presence_checked_at timestamptz;
  v_min int := public.cfg_int('min_profile_photos', 3);
  v_photo_count int;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_me::text, 9901));

  select p.status, p.presence_checked_at into v_status, v_presence_checked_at
    from public.profiles p where p.id = v_me and p.account_type = 'candidate' for update;
  if not found then raise exception 'PROFILE_NOT_FOUND'; end if;
  if v_status not in ('draft', 'active') then raise exception 'ACCOUNT_NOT_ELIGIBLE'; end if;
  if not coalesce((select c.granted from public.consents c
                   where c.user_id = v_me and c.kind = 'biometric'
                   order by c.created_at desc, c.id desc limit 1), false) then
    raise exception 'BIOMETRIC_CONSENT_REQUIRED';
  end if;
  if v_presence_checked_at is not null then
    return jsonb_build_object(
      'status', 'presence_confirmed', 'already_checked', true,
      'photos_pending_review', (select count(*)::int from public.profile_photos
                                where user_id = v_me and moderation = 'pending'),
      'approved_photo_count', public.approved_photo_count(v_me));
  end if;

  select count(*)::int into v_photo_count from public.profile_photos
   where user_id = v_me and moderation <> 'rejected';
  if v_photo_count < v_min then
    return jsonb_build_object('status', 'not_enough_photos', 'required', v_min, 'current', v_photo_count);
  end if;

  perform set_config('zaya.internal', '1', true);
  update public.profiles
     set presence_checked_at = now(),
         verification_status = case
           when public.approved_photo_count(v_me) >= v_min then 'approved'::public.verification_status
           else 'pending'::public.verification_status end,
         status = case when status = 'draft' then 'active' else status end
   where id = v_me;
  perform set_config('zaya.internal', '0', true);

  perform public.write_audit(
    'verification.presence_confirmed', 'profiles', v_me::text,
    jsonb_build_object('profile_status', v_status, 'presence_checked_at', null),
    jsonb_build_object('profile_status', 'active', 'presence_checked_at', now(),
                       'fully_validated', public.approved_photo_count(v_me) >= v_min),
    'Détection locale ML Kit : un visage a suivi la consigne caméra. Contrôle de présence uniquement.'
  );
  return jsonb_build_object(
    'status', 'presence_confirmed',
    'photos_pending_review', (select count(*)::int from public.profile_photos
                              where user_id = v_me and moderation = 'pending'),
    'approved_photo_count', public.approved_photo_count(v_me)
  );
end;
$$;

revoke execute on function public.complete_presence_check() from public, anon;
grant execute on function public.complete_presence_check() to authenticated;

-- Les anciennes versions de l'app déposent déjà un selfie puis appellent request_verification.
-- Elles obtiennent le nouveau résultat automatique après leur test caméra local; le nouveau client ne dépose plus de selfie.
create or replace function public.request_verification(p_selfie_path text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_selfie_path is null or p_selfie_path !~ ('^' || v_me::text || '/selfie-[0-9]+\.jpg$') then
    raise exception 'INVALID_SELFIE_PATH';
  end if;
  if not exists (select 1 from storage.objects o
                 where o.bucket_id = 'verification' and o.name = p_selfie_path) then
    raise exception 'SELFIE_NOT_FOUND';
  end if;
  return public.complete_presence_check();
end;
$$;

-- Une décision de vérification ne vaut jamais approbation de photos de profil.
create or replace function public.admin_decide_verification(
  p_request uuid, p_status public.verification_status, p_reason text
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_req public.verification_requests;
begin
  if not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  if p_status not in ('approved', 'rejected', 'more_info_required', 'redo') then raise exception 'INVALID_STATUS'; end if;
  if p_status <> 'approved' and coalesce(trim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  select * into v_req from public.verification_requests where id = p_request for update;
  if not found then raise exception 'REQUEST_NOT_FOUND'; end if;

  update public.verification_requests
     set status = p_status, decided_by = auth.uid(), decided_at = now(), decision_reason = p_reason
   where id = p_request;
  perform set_config('zaya.internal', '1', true);
  update public.profiles
     set presence_checked_at = case when p_status = 'approved' then coalesce(presence_checked_at, now())
                                    when p_status in ('rejected', 'redo') then null
                                    else presence_checked_at end,
         verification_status = case
           when p_status = 'approved'
             and public.approved_photo_count(v_req.user_id) >= public.cfg_int('min_profile_photos', 3)
             then 'approved'::public.verification_status
           when p_status = 'approved' then 'pending'::public.verification_status
           else p_status end,
         status = case when p_status = 'approved' and status = 'draft' then 'active' else status end
   where id = v_req.user_id;
  perform set_config('zaya.internal', '0', true);
  perform public.write_audit('verification.' || p_status::text, 'verification_requests', p_request::text,
    jsonb_build_object('status', v_req.status), jsonb_build_object('status', p_status), p_reason);
end;
$$;

-- La confirmation de présence est indépendante des photos. La découverte reste protégée par is_discoverable(),
-- qui exige toujours au moins min_profile_photos photos approuvées par l'équipe.
create or replace function public.photos_after_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := coalesce(old.user_id, new.user_id);
  v_count int;
begin
  select count(*)::int into v_count from public.profile_photos
   where user_id = v_user and moderation = 'approved';
  perform set_config('zaya.internal', '1', true);
  if v_count >= public.cfg_int('min_profile_photos', 3)
     and exists (select 1 from public.profiles where id = v_user and presence_checked_at is not null) then
    update public.profiles set verification_status = 'approved',
      status = case when status = 'draft' then 'active' else status end
     where id = v_user and verification_status <> 'approved';
  elsif v_count < public.cfg_int('min_profile_photos', 3) then
    update public.profiles set verification_status = 'pending'
     where id = v_user and verification_status = 'approved';
  end if;
  perform set_config('zaya.internal', '0', true);
  return null;
end;
$$;

-- Défense en profondeur : un compte en aperçu ne peut pas contourner l'interface en appelant
-- une ancienne RPC ou en écrivant directement dans les tables d'interaction.
create or replace function public.require_discoverable_action_member() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_member uuid := nullif(to_jsonb(new) ->> tg_argv[0], '')::uuid;
  v_is_staff boolean := public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]);
begin
  if v_member is null then raise exception 'ACTION_MEMBER_REQUIRED'; end if;
  if auth.uid() is not null and v_member <> auth.uid() and not v_is_staff then
    raise exception 'ACTION_OWNER_MISMATCH';
  end if;
  if auth.uid() = v_member and not v_is_staff and not public.is_discoverable(v_member) then
    raise exception 'PROFILE_NOT_READY';
  end if;
  return new;
end;
$$;

create trigger preview_guard_interests before insert on public.interests
  for each row execute function public.require_discoverable_action_member('from_user');
create trigger preview_guard_passes before insert on public.passes
  for each row execute function public.require_discoverable_action_member('from_user');
create trigger preview_guard_messages before insert on public.messages
  for each row execute function public.require_discoverable_action_member('sender_id');
create trigger preview_guard_posts before insert on public.posts
  for each row execute function public.require_discoverable_action_member('author_id');
create trigger preview_guard_comments before insert on public.comments
  for each row execute function public.require_discoverable_action_member('author_id');
create trigger preview_guard_community_members before insert on public.community_members
  for each row execute function public.require_discoverable_action_member('user_id');
create trigger preview_guard_post_reactions before insert on public.post_reactions
  for each row execute function public.require_discoverable_action_member('user_id');
create trigger preview_guard_saved_posts before insert on public.saved_posts
  for each row execute function public.require_discoverable_action_member('user_id');
create trigger preview_guard_chat_media before insert on public.chat_media_submissions
  for each row execute function public.require_discoverable_action_member('sender_id');
create trigger preview_guard_event_orders before insert on public.event_orders
  for each row execute function public.require_discoverable_action_member('user_id');
create trigger preview_guard_event_promos before insert on public.event_promo_redemptions
  for each row execute function public.require_discoverable_action_member('user_id');

revoke execute on function public.require_discoverable_action_member() from public, anon, authenticated;

-- Un membre en aperçu peut lire le fil, mais ni passer ni réouvrir des profils avant l'approbation des photos.
create or replace function public.pass_profile(p_target uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_swipe jsonb;
begin
  if v_me is null or v_me = p_target then raise exception 'INVALID_TARGET'; end if;
  if not public.is_discoverable(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  if not public.is_discoverable(p_target) or public.blocked_between(v_me, p_target) then
    raise exception 'TARGET_UNAVAILABLE';
  end if;
  v_swipe := public.consume_swipe(v_me, p_target, 'pass');
  if not (v_swipe ->> 'ok')::boolean then raise exception 'SWIPE_QUOTA_REACHED'; end if;
  insert into public.passes (from_user, to_user) values (v_me, p_target)
    on conflict (from_user, to_user) do update set created_at = now();
end;
$$;

create or replace function public.rewind_last_pass() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_depth int;
  v_target uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_discoverable(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  v_depth := case when public.is_premium(v_me) then public.cfg_int('rewind_depth_premium', 10)
                  else public.cfg_int('rewind_depth_free', 1) end;
  select r.target_id into v_target
  from (select e.target_id, e.created_at from public.swipe_events e
        where e.user_id = v_me and e.action = 'pass'
        order by e.created_at desc, e.id desc limit greatest(v_depth, 0)) r
  where exists (select 1 from public.passes x where x.from_user = v_me and x.to_user = r.target_id)
    and public.is_discoverable(r.target_id) and not public.blocked_between(v_me, r.target_id)
  order by r.created_at desc limit 1;
  if v_target is null then return jsonb_build_object('status', 'nothing'); end if;

  delete from public.passes where from_user = v_me and to_user = v_target;
  return (
    select jsonb_build_object(
      'status', 'rewound', 'id', c.id, 'display_name', c.display_name,
      'age', public.age_of(c.birth_date), 'city', ci.name, 'country_code', c.country_code,
      'bio', c.bio, 'marriage_horizon', c.marriage_horizon,
      'profession', coalesce(pr.label_fr, c.profession_other),
      'languages', to_jsonb(c.languages), 'interests', to_jsonb(c.interests),
      'is_verified', true, 'is_premium', public.is_premium(c.id),
      'photo_path', (select ph.storage_path from public.profile_photos ph
                     where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
                     order by ph.position limit 1))
    from public.profiles c
    left join public.cities ci on ci.id = c.city_id
    left join public.professions pr on pr.id = c.profession_id
    where c.id = v_target);
end;
$$;

-- L’aperçu est en lecture seule : les réservations (même gratuites) attendent aussi la validation complète.
create or replace function public.my_event_quote(
  p_event uuid, p_quantity int, p_promo_code text default null
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_event public.zaya_events;
  v_subtotal bigint;
  v_discount bigint := 0;
  v_promo_valid boolean := false;
  v_code text := nullif(upper(btrim(p_promo_code)), '');
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_discoverable(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  if p_quantity not between 1 and 8 then raise exception 'INVALID_EVENT_QUANTITY'; end if;
  select * into v_event from public.zaya_events e
   where e.id = p_event and e.status = 'published' and e.starts_at > now();
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_event.reserved_count + p_quantity > v_event.capacity then raise exception 'EVENT_SOLD_OUT'; end if;
  v_subtotal := v_event.ticket_price_gnf * p_quantity;
  if v_code is not null and v_event.promo_code = v_code and v_event.promo_percent is not null
     and (v_event.promo_limit is null or (select count(*) from public.event_promo_redemptions r where r.event_id = p_event) < v_event.promo_limit)
     and not exists (select 1 from public.event_promo_redemptions r where r.event_id = p_event and r.user_id = v_me) then
    v_promo_valid := true;
    v_discount := floor(v_subtotal * v_event.promo_percent / 100.0)::bigint;
  end if;
  return jsonb_build_object('subtotal_gnf', v_subtotal, 'discount_gnf', v_discount,
                            'total_gnf', v_subtotal - v_discount, 'promo_valid', v_promo_valid);
end;
$$;

create or replace function public.my_event_reserve_free(
  p_event uuid, p_quantity int, p_promo_code text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_event public.zaya_events;
  v_quote jsonb;
  v_order uuid;
  v_reference text;
  v_subtotal bigint;
  v_discount bigint;
  v_total bigint;
  v_promo_valid boolean;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_discoverable(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  if p_quantity not between 1 and 8 then raise exception 'INVALID_EVENT_QUANTITY'; end if;
  select * into v_event from public.zaya_events e
   where e.id = p_event and e.status = 'published' and e.starts_at > now() for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_event.reserved_count + p_quantity > v_event.capacity then raise exception 'EVENT_SOLD_OUT'; end if;
  v_quote := public.my_event_quote(p_event, p_quantity, p_promo_code);
  v_subtotal := (v_quote ->> 'subtotal_gnf')::bigint;
  v_discount := (v_quote ->> 'discount_gnf')::bigint;
  v_total := (v_quote ->> 'total_gnf')::bigint;
  v_promo_valid := (v_quote ->> 'promo_valid')::boolean;
  if v_total > 0 then raise exception 'EVENT_PAYMENT_NOT_CONFIGURED'; end if;
  update public.zaya_events set reserved_count = reserved_count + p_quantity where id = p_event;
  v_reference := 'ZE-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  insert into public.event_orders(reference, idempotency_key, user_id, event_id, quantity, unit_price_gnf,
                                  subtotal_gnf, discount_gnf, total_gnf, promo_code)
  values (v_reference, gen_random_uuid(), v_me, p_event, p_quantity, v_event.ticket_price_gnf,
          v_subtotal, v_discount, v_total, case when v_promo_valid then upper(btrim(p_promo_code)) end)
  returning id into v_order;
  insert into public.event_order_events(order_id, status, source, actor)
    values (v_order, 'reserved', 'free_reservation', v_me);
  if v_promo_valid and v_discount > 0 then
    insert into public.event_promo_redemptions(event_id, order_id, user_id, code, discount_gnf)
    values (p_event, v_order, v_me, upper(btrim(p_promo_code)), v_discount);
  end if;
  return jsonb_build_object('reference', v_reference, 'quantity', p_quantity);
end;
$$;

comment on function public.complete_presence_check() is
  'Confirme le contrôle local de présence seulement; ne confirme pas une identité et ne modifie pas la modération des photos.';
comment on function public.photos_after_change() is
  'Le statut de validation complète suit la présence confirmée et le seuil de photos approuvées; les nouveaux comptes restent en lecture seule jusque-là.';
$m0099$;
    raise notice '0099_presence_check_required_signup : appliquée';
  end if;
end $zaya$;

commit;
