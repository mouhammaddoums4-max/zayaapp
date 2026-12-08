-- ZAYA — MISE À JOUR : migration 0131 (inscription payante : accès complet après paiement unique).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.djomy_settle_premium_payment(text,text,text,bigint,text,text,text,text)') is null then raise exception 'La mise a jour 0124 (tunnel de paiement Djomy) doit d''abord etre appliquee.'; end if;
  if to_regprocedure('public.discovery_feed(integer)') is null then raise exception 'Les fonctions de decouverte doivent d''abord etre installees.'; end if;
end $zaya$;

-- ═════════════════════════════ 0131_inscription_payante.sql
do $zaya$
begin
  if to_regprocedure('public.has_full_access(uuid)') is not null and to_regprocedure('public.djomy_create_access_order(uuid)') is not null and to_regprocedure('public.discovery_feed__acces(integer)') is not null then
    raise notice '0131_inscription_payante : déjà présente, ignorée';
  else
    execute $m0131$
-- 0131 : inscription payante (demande du propriétaire du 03/12/2026).
--
-- Après l'inscription, un membre paie UNE SEULE FOIS access_fee_gnf (10 000 GNF) pour débloquer toute l'application :
-- Mariage, Explorer, Affinités, Foyer et la messagerie. Avant paiement, seul l'onglet Profil reste utilisable.
-- Deux moyens : Djomy (APK installé directement) et Google Play (version Play Store, à brancher : voir plus bas).
-- Premium compris : un membre Premium a l'accès (access_fee_premium_included). L'équipe ZAYA n'est jamais bloquée.
--
-- Contrôle CÔTÉ SERVEUR (AGENTS.md) :
--   * lectures : chaque fonction des onglets bloqués est précédée de require_full_access() (renommée en
--     <nom>__acces, appelée par une enveloppe de même nom). ATTENTION aux migrations suivantes : un
--     « create or replace function » sur l'une de ces fonctions retire le contrôle. Les tests SQL le détectent
--     (donnees_acces_tests.mjs) ;
--   * actions : garde BEFORE INSERT sur les tables d'interaction (likes, passages, messages, publications…),
--     indépendante des fonctions qui écrivent.
-- Historique des déblocages append-only (member_access_events) : une correction (remboursement, retrait) est un
-- nouvel événement, jamais un effacement.
-- Installée DÉSACTIVÉE (access_fee_enabled = false) : à activer quand l'application affichant l'écran de déblocage
-- est installée, sinon les écrans d'un compte non payé afficheraient des erreurs.

-- ───────────── Réglages (aucun prix en dur dans l'application)
insert into public.app_config (key, value, description, is_public) values
  ('access_fee_enabled', 'false'::jsonb, 'Inscription payante : accès complet après paiement unique', true),
  ('access_fee_gnf', '10000'::jsonb, 'Prix de l’accès complet, payé une seule fois (GNF)', true),
  ('access_fee_premium_included', 'true'::jsonb, 'Un membre Premium a l’accès complet sans payer l’inscription', true),
  ('access_fee_djomy_enabled', 'true'::jsonb, 'Paiement de l’accès par Djomy (APK installé directement)', true),
  ('access_fee_google_play_enabled', 'false'::jsonb, 'Paiement de l’accès par Google Play (version Play Store)', true),
  ('access_fee_google_play_product', '""'::jsonb, 'Identifiant du produit Google Play de l’accès', true),
  ('access_fee_exempt_before', 'null'::jsonb, 'Comptes créés avant cette date : accès offert (null = personne)', false)
on conflict (key) do nothing;

-- ───────────── Historique des déblocages (append-only)
create table public.member_access_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id),
  action text not null check (action in ('granted', 'revoked')),
  source text not null check (source in ('djomy', 'google_play', 'admin')),
  reference text,
  amount_gnf bigint not null default 0 check (amount_gnf >= 0),
  actor uuid,
  reason text,
  created_at timestamptz not null default now()
);
create index member_access_events_user_idx on public.member_access_events (user_id, id desc);
create unique index member_access_events_ref_idx on public.member_access_events (reference, action)
  where reference is not null;
alter table public.member_access_events enable row level security;
create policy member_access_events_own on public.member_access_events
  for select to authenticated using (user_id = auth.uid());
revoke all on public.member_access_events from anon;
revoke insert, update, delete on public.member_access_events from authenticated;
grant select on public.member_access_events to authenticated;
create trigger member_access_events_append_only before update or delete on public.member_access_events
  for each row execute function public.forbid_change();

-- ───────────── Droit d'accès
create function public.has_full_access(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_user is not null and (
    not public.cfg_bool('access_fee_enabled', false)
    or exists (select 1 from public.staff_roles s where s.user_id = p_user)
    or coalesce((select e.action = 'granted' from public.member_access_events e
                  where e.user_id = p_user order by e.id desc limit 1), false)
    or (public.cfg_bool('access_fee_premium_included', true) and public.is_premium(p_user))
    or exists (select 1 from public.profiles p, public.app_config c
                where p.id = p_user and c.key = 'access_fee_exempt_before' and jsonb_typeof(c.value) = 'string'
                  and p.created_at < (c.value #>> '{}')::timestamptz)
  );
$$;

create function public.require_full_access() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.has_full_access(auth.uid()) then
    raise exception 'ACCESS_FEE_REQUIRED';
  end if;
end;
$$;

create function public.my_access_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  return jsonb_build_object(
    'enabled', public.cfg_bool('access_fee_enabled', false),
    'has_access', public.has_full_access(v_me),
    'price_gnf', public.cfg_int('access_fee_gnf', 10000),
    'currency', 'GNF',
    'djomy', public.cfg_bool('access_fee_djomy_enabled', true),
    'google_play', public.cfg_bool('access_fee_google_play_enabled', false),
    'google_play_product', (select c.value #>> '{}' from public.app_config c where c.key = 'access_fee_google_play_product'));
end;
$$;

-- Déblocage après paiement confirmé par le prestataire (règlement Djomy, vérification Google Play). Idempotent.
create function public.grant_full_access(p_user uuid, p_source text, p_reference text, p_amount_gnf bigint)
returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if p_user is null or p_source not in ('djomy', 'google_play') or coalesce(btrim(p_reference), '') = '' then
    raise exception 'INVALID_ACCESS_GRANT';
  end if;
  insert into public.member_access_events (user_id, action, source, reference, amount_gnf, reason)
    values (p_user, 'granted', p_source, p_reference, greatest(coalesce(p_amount_gnf, 0), 0), 'Paiement confirmé')
  on conflict (reference, action) where reference is not null do nothing;
  return found;
end;
$$;

create function public.revoke_full_access(p_user uuid, p_source text, p_reference text, p_reason text)
returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if p_user is null or coalesce(btrim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  insert into public.member_access_events (user_id, action, source, reference, actor, reason)
    values (p_user, 'revoked', p_source, p_reference, auth.uid(), p_reason)
  on conflict (reference, action) where reference is not null do nothing;
  return found;
end;
$$;

-- Accès offert ou retiré par un administrateur (geste commercial, erreur, litige) : motif obligatoire, tracé.
create function public.admin_set_full_access(p_user uuid, p_granted boolean, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then raise exception 'FORBIDDEN'; end if;
  if coalesce(btrim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  if not exists (select 1 from public.profiles where id = p_user) then raise exception 'PROFILE_NOT_FOUND'; end if;
  insert into public.member_access_events (user_id, action, source, actor, reason)
    values (p_user, case when p_granted then 'granted' else 'revoked' end, 'admin', auth.uid(), btrim(p_reason));
  perform public.write_audit(case when p_granted then 'access.granted' else 'access.revoked' end, 'profiles',
    p_user::text, null, jsonb_build_object('granted', p_granted), btrim(p_reason));
end;
$$;

revoke execute on function public.has_full_access(uuid), public.require_full_access(),
  public.grant_full_access(uuid, text, text, bigint), public.revoke_full_access(uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.grant_full_access(uuid, text, text, bigint),
  public.revoke_full_access(uuid, text, text, text) to service_role;
revoke execute on function public.my_access_status(), public.admin_set_full_access(uuid, boolean, text) from public, anon;
grant execute on function public.my_access_status(), public.admin_set_full_access(uuid, boolean, text) to authenticated;

-- ───────────── Garde des actions (indépendante des fonctions qui écrivent)
create function public.require_full_access_member() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_member uuid := nullif(to_jsonb(new) ->> tg_argv[0], '')::uuid;
begin
  if auth.uid() is not null and v_member = auth.uid() and not public.has_full_access(v_member) then
    raise exception 'ACCESS_FEE_REQUIRED';
  end if;
  return new;
end;
$$;
revoke execute on function public.require_full_access_member() from public, anon, authenticated;

do $$
declare
  v_guard record;
begin
  for v_guard in
    select * from (values
      ('interests', 'from_user'), ('passes', 'from_user'), ('messages', 'sender_id'), ('message_reactions', 'user_id'),
      ('profile_views', 'viewer'), ('rematch_requests', 'requester'), ('call_invites', 'caller_id'),
      ('posts', 'author_id'), ('comments', 'author_id'), ('post_reactions', 'user_id'),
      ('community_members', 'user_id'), ('saved_posts', 'user_id'), ('challenge_claims', 'user_id')
    ) as g(tbl, col)
  loop
    if to_regclass('public.' || v_guard.tbl) is not null then
      execute format('create trigger access_guard_%s before insert on public.%I
                        for each row execute function public.require_full_access_member(%L)',
                     v_guard.tbl, v_guard.tbl, v_guard.col);
    end if;
  end loop;
end $$;

-- ───────────── Garde des lectures des onglets bloqués (Mariage, Explorer, Affinités, Foyer, messagerie)
do $$
declare
  v_fn record;
  v_inner text;
  v_call text;
  v_body text;
  v_names constant text[] := array[
    -- Mariage
    'discovery_feed', 'discovery_feed_nearby', 'discovery_feed_quick_filter',
    -- Explorer
    'my_viewed_profiles', 'my_new_members', 'my_online_discovery_profiles', 'my_explore_history',
    'my_profile_visitors', 'received_interests', 'my_sent_interests', 'my_sent_likes_activity', 'received_flowers',
    'my_sent_flowers', 'destiny_recommendations', 'events_feed', 'my_challenges',
    -- Affinités
    'my_daily_match', 'pulse_feed', 'my_birthday_matches',
    -- Foyer
    'list_communities', 'community_feed', 'community_post', 'post_comments', 'saved_community_posts',
    -- Messagerie
    'my_matches', 'my_online_matches', 'my_match_last_seen', 'my_conversation_slots', 'my_ended_matches',
    'my_rematch_requests'];
begin
  for v_fn in
    select p.oid, p.proname, pg_get_function_arguments(p.oid) as args,
           pg_get_function_identity_arguments(p.oid) as idargs, pg_get_function_result(p.oid) as res,
           p.proretset, p.pronargs
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = any (v_names)
  loop
    v_inner := v_fn.proname || '__acces';
    execute format('alter function public.%I(%s) rename to %I', v_fn.proname, v_fn.idargs, v_inner);
    execute format('revoke all on function public.%I(%s) from public, anon, authenticated', v_inner, v_fn.idargs);
    v_call := coalesce((select string_agg('$' || i, ', ') from generate_series(1, v_fn.pronargs) i), '');
    v_body := case
      when v_fn.proretset then format('begin perform public.require_full_access(); return query select * from public.%I(%s); end;', v_inner, v_call)
      when v_fn.res = 'void' then format('begin perform public.require_full_access(); perform public.%I(%s); end;', v_inner, v_call)
      else format('begin perform public.require_full_access(); return public.%I(%s); end;', v_inner, v_call)
    end;
    execute format('create function public.%I(%s) returns %s language plpgsql security definer set search_path = public as %L',
                   v_fn.proname, v_fn.args, v_fn.res, v_body);
    execute format('revoke all on function public.%I(%s) from public, anon', v_fn.proname, v_fn.idargs);
    execute format('grant execute on function public.%I(%s) to authenticated, service_role', v_fn.proname, v_fn.idargs);
  end loop;
end $$;

-- ───────────── Paiement de l'accès par Djomy (même tunnel que Premium, Boost et crédits ; références ZA-)
alter table public.transactions drop constraint transactions_service_check;
alter table public.transactions add constraint transactions_service_check
  check (service in ('premium', 'boost', 'shop', 'event', 'counsel', 'credits', 'access'));

create function public.djomy_create_access_order(p_user uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_reference text;
  v_tx uuid;
  v_amount bigint := public.cfg_int('access_fee_gnf', 10000);
  v_max_pending int := public.djomy_config_int('event_payment_max_pending_per_user', 3, 1, 10);
  v_max_hour int := public.djomy_config_int('event_payment_max_orders_per_hour', 10, 1, 50);
begin
  if not public.cfg_bool('access_fee_djomy_enabled', true) then raise exception 'ACCESS_PAYMENT_NOT_CONFIGURED'; end if;
  if p_user is null or not exists (select 1 from public.profiles where id = p_user and status in ('active', 'draft')) then
    raise exception 'PROFILE_NOT_READY';
  end if;
  if public.has_full_access(p_user) then raise exception 'ACCESS_ALREADY_GRANTED'; end if;
  if v_amount <= 0 then raise exception 'ACCESS_PRICE_NOT_SET'; end if;

  perform pg_advisory_xact_lock(hashtextextended('djomy_premium:' || p_user::text, 0));
  perform public.djomy_expire_stale_premium_orders(p_user);
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'access' and provider = 'djomy_sandbox'
         and created_at > now() - interval '1 hour') >= v_max_hour then
    raise exception 'EVENT_PAYMENT_RATE_LIMITED';
  end if;
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'access' and provider = 'djomy_sandbox' and status = 'pending') >= v_max_pending then
    raise exception 'EVENT_PAYMENT_TOO_MANY_PENDING';
  end if;

  v_reference := 'ZA-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));
  insert into public.transactions(reference, user_id, service, order_ref, amount, currency, method, provider, status,
                                  idempotency_key)
  values (v_reference, p_user, 'access', 'access:' || v_amount, v_amount, 'GNF', 'djomy_gateway', 'djomy_sandbox',
          'pending', gen_random_uuid()::text)
  returning id into v_tx;
  insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
    values (v_tx, null, 'pending', 'djomy_sandbox', p_user);

  return jsonb_build_object('reference', v_reference, 'total_gnf', v_amount, 'currency', 'GNF',
    'expires_at', now() + make_interval(mins => public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240)));
end;
$$;
revoke execute on function public.djomy_create_access_order(uuid) from public, anon, authenticated;
grant execute on function public.djomy_create_access_order(uuid) to service_role;

-- Tunnel Djomy repris de 0124 (dernière version), avec le seul ajout du produit « access » (références ZA-).
create or replace function public.djomy_expire_stale_premium_orders(p_user uuid) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
  v_count int := 0;
begin
  for v_tx in
    select t.* from public.transactions t
     where t.user_id = p_user and t.service in ('premium', 'boost', 'credits', 'access') and t.provider = 'djomy_sandbox'
       and t.status = 'pending'
       and t.created_at < now() - make_interval(mins => public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240))
     for update of t skip locked
  loop
    update public.transactions set status = 'failed', failure_reason = 'payment_expired' where id = v_tx.id;
    insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
      values (v_tx.id, 'pending', 'failed', 'payment_expired', null);
    insert into public.event_payment_verifications(payment_transaction_id, merchant_reference, source, outcome, reason)
      values (v_tx.id, v_tx.reference, 'expiry', 'failed', 'pending_expired');
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.djomy_record_premium_attempt(
  p_reference text, p_status text, p_transaction_id text default null, p_error_code text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
begin
  if p_status not in ('ready', 'failed', 'unknown') then raise exception 'INVALID_PAYMENT_ATTEMPT_STATUS'; end if;
  select * into v_tx from public.transactions
   where reference = p_reference and service in ('premium', 'boost', 'credits', 'access') and provider = 'djomy_sandbox' for update;
  if not found then raise exception 'PREMIUM_ORDER_NOT_FOUND'; end if;
  if p_status = 'ready' then
    if p_transaction_id is null or p_transaction_id !~ '^[A-Za-z0-9-]{8,80}$' then raise exception 'INVALID_TRANSACTION_ID'; end if;
    if v_tx.provider_ref is not null then raise exception 'TRANSACTION_ALREADY_BOUND'; end if;
    update public.transactions set provider_ref = p_transaction_id where id = v_tx.id;
  elsif p_status = 'failed' and v_tx.status = 'pending' then
    update public.transactions set status = 'failed', failure_reason = left(coalesce(p_error_code, 'provider_error'), 80)
     where id = v_tx.id;
    insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
      values (v_tx.id, 'pending', 'failed', 'djomy_gateway', null);
  elsif p_status = 'unknown' then
    update public.transactions set failure_reason = left(coalesce(p_error_code, 'provider_uncertain'), 80) where id = v_tx.id;
  end if;
end;
$$;

create or replace function public.djomy_begin_premium_check(p_user uuid, p_reference text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
  v_checkable boolean;
begin
  if p_user is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_tx from public.transactions
   where reference = p_reference and user_id = p_user and service in ('premium', 'boost', 'credits', 'access')
     and provider = 'djomy_sandbox';
  if not found then raise exception 'PREMIUM_ORDER_NOT_FOUND'; end if;
  v_checkable := v_tx.provider_ref is not null and (
    v_tx.status = 'pending'
    or (v_tx.status = 'failed' and v_tx.failure_reason = 'payment_expired' and v_tx.created_at > now() - interval '7 days')
  );
  if v_checkable then
    if exists (select 1 from public.event_payment_verifications
                where payment_transaction_id = v_tx.id and source = 'member_check' and created_at > now() - interval '5 seconds') then
      raise exception 'PAYMENT_CHECK_TOO_SOON';
    end if;
    if (select count(*) from public.event_payment_verifications
         where payment_transaction_id = v_tx.id and source = 'member_check') >= 60 then
      raise exception 'PAYMENT_CHECK_LIMIT';
    end if;
    insert into public.event_payment_verifications(payment_transaction_id, merchant_reference, source,
      provider_transaction_id, outcome)
    values (v_tx.id, v_tx.reference, 'member_check', v_tx.provider_ref, 'requested');
  end if;
  return jsonb_build_object('reference', v_tx.reference, 'plan_code', v_tx.order_ref,
    'status', public.djomy_premium_client_status(v_tx), 'checkable', v_checkable,
    'transaction_id', case when v_checkable then v_tx.provider_ref end);
end;
$$;

create or replace function public.my_premium_payment_status(p_reference text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_tx public.transactions;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_tx from public.transactions
   where reference = p_reference and user_id = auth.uid() and service in ('premium', 'boost', 'credits', 'access');
  if not found then raise exception 'PREMIUM_ORDER_NOT_FOUND'; end if;
  return jsonb_build_object('reference', v_tx.reference, 'plan_code', v_tx.order_ref,
    'status', public.djomy_premium_client_status(v_tx));
end;
$$;

create or replace function public.djomy_settle_premium_payment(
  p_reference text, p_transaction_id text, p_provider_status text, p_paid_amount bigint, p_currency text,
  p_source text, p_event_id text default null, p_event_type text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
  v_tx_id uuid;
  v_plan public.premium_plans;
  v_status text := upper(coalesce(p_provider_status, ''));
  v_currency text := upper(nullif(btrim(p_currency), ''));
  v_type text := coalesce(p_event_type, '');
  v_next public.transaction_status;
  v_accepted boolean := false;
  v_reason text;
  v_start timestamptz;
  v_end timestamptz;
  v_grant uuid;
  v_minutes int;
  v_credits int;
begin
  if p_source not in ('webhook', 'member_check') then raise exception 'INVALID_PAYMENT_SOURCE'; end if;
  if p_source = 'webhook' and (p_event_id is null or v_type not like 'payment.%') then raise exception 'INVALID_DJOMY_WEBHOOK'; end if;

  if p_reference is not null and p_reference ~ '^Z[PBCA]-[0-9A-F]{16}$' then
    select id into v_tx_id from public.transactions
     where reference = p_reference and service in ('premium', 'boost', 'credits', 'access');
  end if;
  if v_tx_id is null and p_transaction_id is not null then
    select id into v_tx_id from public.transactions
     where provider = 'djomy_sandbox' and provider_ref = p_transaction_id and service in ('premium', 'boost', 'credits', 'access');
  end if;
  if v_tx_id is not null then
    select * into v_tx from public.transactions where id = v_tx_id for update;
  end if;

  if v_tx_id is null then
    if p_event_id is not null then
      insert into public.event_payment_webhook_events(event_id, event_type, merchant_reference, provider_transaction_id,
        provider_status, paid_amount_gnf, currency, accepted, reason, api_status)
      values (p_event_id, v_type, left(p_reference, 80), left(p_transaction_id, 80), left(v_status, 40), p_paid_amount,
        left(v_currency, 16), false, 'unknown_order', left(v_status, 40))
      on conflict (event_id) do nothing;
    end if;
    insert into public.event_payment_verifications(merchant_reference, source, provider_transaction_id, provider_status,
      paid_amount_gnf, currency, outcome, reason)
    values (left(p_reference, 80), p_source, left(p_transaction_id, 80), left(v_status, 40), p_paid_amount,
      left(v_currency, 16), 'unchanged', 'unknown_order');
    return jsonb_build_object('accepted', false, 'reason', 'unknown_order');
  end if;

  if p_event_id is not null and exists (select 1 from public.event_payment_webhook_events where event_id = p_event_id) then
    return jsonb_build_object('accepted', true, 'duplicate', true);
  end if;

  if v_tx.provider_ref is null then
    v_reason := 'transaction_not_bound';
  elsif p_transaction_id is distinct from v_tx.provider_ref then
    v_reason := 'transaction_mismatch';
  elsif p_source = 'webhook' and v_type = 'payment.refunded' then
    if v_tx.status = 'confirmed' then v_next := 'refunded'; v_accepted := true;
    else v_reason := 'order_not_paid'; end if;
  elsif v_status = 'SUCCESS' then
    if p_paid_amount is not null and p_paid_amount < v_tx.amount then
      v_reason := 'amount_mismatch';
    elsif v_currency is not null and v_currency <> 'GNF' then
      v_reason := 'currency_mismatch';
    elsif v_tx.status = 'confirmed' then
      v_accepted := true; v_reason := 'already_paid';
    elsif v_tx.status = 'pending' then
      v_next := 'confirmed'; v_accepted := true;
    elsif v_tx.status = 'failed' and v_tx.failure_reason = 'payment_expired' then
      v_next := 'confirmed'; v_accepted := true; v_reason := 'paid_after_expiry';
    else
      v_reason := 'paid_but_order_' || v_tx.status::text || '_needs_refund';
    end if;
  elsif v_status in ('FAILED', 'CANCELLED')
        or (p_source = 'webhook' and v_type in ('payment.failed', 'payment.cancelled', 'payment.timeout')) then
    if v_tx.status = 'pending' then
      v_next := case when v_status = 'CANCELLED' or v_type = 'payment.cancelled' then 'cancelled' else 'failed' end;
      v_accepted := true;
    else
      v_accepted := true; v_reason := 'order_not_pending';
    end if;
  else
    v_accepted := true;
  end if;

  if p_event_id is not null then
    insert into public.event_payment_webhook_events(event_id, event_type, merchant_reference, provider_transaction_id,
      provider_status, paid_amount_gnf, currency, accepted, reason, api_status)
    values (p_event_id, v_type, v_tx.reference, left(p_transaction_id, 80), left(v_status, 40), p_paid_amount,
      left(v_currency, 16), v_accepted, v_reason, left(v_status, 40));
  end if;
  insert into public.event_payment_verifications(payment_transaction_id, merchant_reference, source,
    provider_transaction_id, provider_status, paid_amount_gnf, currency, outcome, reason)
  values (v_tx.id, v_tx.reference, p_source, left(p_transaction_id, 80), left(v_status, 40), p_paid_amount,
    left(v_currency, 16), coalesce(v_next::text, 'unchanged'), v_reason);

  if v_next is not null then
    update public.transactions
       set status = v_next,
           confirmed_at = case when v_next = 'confirmed' then now() else confirmed_at end,
           failure_reason = case when v_next in ('failed', 'cancelled') then left(coalesce(nullif(v_status, ''), v_type), 80) else failure_reason end
     where id = v_tx.id;
    insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
      values (v_tx.id, v_tx.status, v_next, case when p_source = 'webhook' then 'djomy_webhook' else 'djomy_api_check' end, null);

    if v_next = 'confirmed' and v_tx.service = 'premium' then
      select * into v_plan from public.premium_plans where code = v_tx.order_ref;
      v_start := greatest(now(), coalesce((select max(g.ends_at) from public.premium_grants g
                                            where g.user_id = v_tx.user_id and g.status = 'active' and g.ends_at > now()), now()));
      v_end := v_start + make_interval(days => v_plan.duration_days);
      insert into public.premium_grants(user_id, source, status, starts_at, ends_at, transaction_id, reason, origin)
      values (v_tx.user_id, 'purchase', 'active', v_start, v_end, v_tx.id, 'Achat Djomy sandbox ' || v_tx.reference, 'djomy_sandbox')
      returning id into v_grant;
      insert into public.premium_events(grant_id, user_id, action, actor, new_starts_at, new_ends_at, new_status,
        reason, origin, transaction_id)
      values (v_grant, v_tx.user_id, 'granted', null, v_start, v_end, 'active', 'Achat Djomy sandbox', 'djomy_sandbox', v_tx.id);
    elsif v_next = 'confirmed' and v_tx.service = 'boost' then
      v_minutes := greatest(10, least(1440, coalesce(nullif(split_part(v_tx.order_ref, ':', 2), '')::int, 60)));
      v_start := greatest(now(), coalesce((select max(b.ends_at) from public.profile_boosts b
                                            where b.user_id = v_tx.user_id and b.status = 'active' and b.ends_at > now()), now()));
      insert into public.profile_boosts(user_id, transaction_id, starts_at, ends_at, source)
      values (v_tx.user_id, v_tx.id, v_start, v_start + make_interval(mins => v_minutes), 'purchase');
    elsif v_next = 'confirmed' and v_tx.service = 'credits' then
      -- Crédits figés sur la commande (« credits:<pack>:<nombre> »).
      v_credits := nullif(split_part(v_tx.order_ref, ':', 3), '')::int;
      if v_credits is null or v_credits <= 0 then raise exception 'CREDIT_ORDER_INVALID'; end if;
      insert into public.credit_ledger(user_id, delta, reason, transaction_id)
        values (v_tx.user_id, v_credits, 'purchase', v_tx.id);
    elsif v_next = 'confirmed' and v_tx.service = 'access' then
      perform public.grant_full_access(v_tx.user_id, 'djomy', v_tx.reference, v_tx.amount::bigint);
    elsif v_next = 'refunded' and v_tx.service = 'access' then
      perform public.revoke_full_access(v_tx.user_id, 'djomy', v_tx.reference, 'Remboursement Djomy');
    elsif v_next = 'refunded' and v_tx.service = 'premium' then
      for v_grant in select id from public.premium_grants where transaction_id = v_tx.id and status = 'active' loop
        update public.premium_grants set status = 'revoked', revoked_at = now() where id = v_grant;
        insert into public.premium_events(grant_id, user_id, action, actor, old_status, new_status, reason, origin,
          transaction_id)
        values (v_grant, v_tx.user_id, 'revoked', null, 'active', 'revoked', 'Remboursement Djomy', 'djomy_sandbox', v_tx.id);
      end loop;
    elsif v_next = 'refunded' and v_tx.service = 'boost' then
      update public.profile_boosts set status = 'revoked', revoked_at = now()
       where transaction_id = v_tx.id and status = 'active';
    elsif v_next = 'refunded' and v_tx.service = 'credits' then
      -- Les crédits achetés sont retirés (le solde peut devenir négatif s'ils ont déjà été dépensés).
      insert into public.credit_ledger(user_id, delta, reason, transaction_id)
      select v_tx.user_id, -l.delta, 'refund', v_tx.id from public.credit_ledger l
       where l.transaction_id = v_tx.id and l.reason = 'purchase';
    end if;
  end if;

  return jsonb_build_object('accepted', v_accepted, 'reason', v_reason, 'reference', v_tx.reference,
    'status', case when v_next is not null then
                case v_next when 'confirmed' then 'paid' else v_next::text end
              else public.djomy_premium_client_status(v_tx) end);
end;
$$;
$m0131$;
    raise notice '0131_inscription_payante : appliquée';
  end if;
end $zaya$;

commit;
