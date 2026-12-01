-- ZAYA — MISE À JOUR : migrations 0112 et 0117 (billets payants Djomy sandbox, confirmation verifiee aupres de Djomy).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.event_orders') is null or to_regclass('public.zaya_events') is null or to_regprocedure('public.is_discoverable(uuid)') is null then raise exception 'Les evenements admin 0082 et la regle de profil valide 0099 doivent d''abord etre appliques.'; end if;
end $zaya$;

-- ═════════════════════════════ 0112_djomy_sandbox_event_tickets.sql
do $zaya$
begin
  if to_regclass('public.event_payment_attempts') is not null then
    raise notice '0112_djomy_sandbox_event_tickets : déjà présente, ignorée';
  else
    execute $m0112$
-- Paiements de billets Djomy en sandbox uniquement.
-- Aucun secret marchand n'est stocké dans PostgreSQL, Git ou l'application mobile.

insert into public.app_config (key, value, description, is_public)
values (
  'event_ticket_payments_enabled',
  'true'::jsonb,
  'Active uniquement le paiement sandbox Djomy des billets. Le endpoint Djomy est codé en sandbox.',
  true
)
on conflict (key) do nothing;

create table public.event_payment_attempts (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.event_orders(id),
  provider text not null default 'djomy_sandbox' check (provider = 'djomy_sandbox'),
  status text not null check (status in ('ready', 'failed', 'unknown')),
  provider_transaction_id text,
  checkout_url text check (checkout_url is null or checkout_url ~ '^https://[^[:space:]]+$'),
  error_code text,
  created_at timestamptz not null default now(),
  check ((status = 'ready' and checkout_url is not null) or status <> 'ready')
);
create index event_payment_attempts_order_idx on public.event_payment_attempts(order_id, id desc);
create unique index event_payment_attempts_provider_tx_idx on public.event_payment_attempts(provider_transaction_id)
  where provider_transaction_id is not null;
alter table public.event_payment_attempts enable row level security;
revoke all on public.event_payment_attempts from public, anon, authenticated;
create trigger event_payment_attempts_append_only before update or delete on public.event_payment_attempts
  for each row execute function public.forbid_change();

create table public.event_payment_webhook_events (
  event_id uuid primary key,
  event_type text not null,
  order_id uuid references public.event_orders(id),
  merchant_reference text,
  provider_transaction_id text,
  provider_status text,
  paid_amount_gnf bigint,
  currency text,
  accepted boolean not null,
  reason text,
  created_at timestamptz not null default now()
);
alter table public.event_payment_webhook_events enable row level security;
revoke all on public.event_payment_webhook_events from public, anon, authenticated;
create trigger event_payment_webhook_events_append_only before update or delete on public.event_payment_webhook_events
  for each row execute function public.forbid_change();

create function public.djomy_create_event_payment_order(
  p_user uuid, p_event uuid, p_quantity int, p_promo_code text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_event public.zaya_events;
  v_subtotal bigint;
  v_discount bigint := 0;
  v_promo_valid boolean := false;
  v_code text := nullif(upper(btrim(p_promo_code)), '');
  v_reference text;
  v_order uuid;
  v_latest_status text;
  v_pending_promos int := 0;
begin
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'event_ticket_payments_enabled'), false) is not true then
    raise exception 'EVENT_PAYMENT_NOT_CONFIGURED';
  end if;
  if p_user is null or not public.is_discoverable(p_user) then raise exception 'PROFILE_NOT_READY'; end if;
  if p_quantity not between 1 and 8 then raise exception 'INVALID_EVENT_QUANTITY'; end if;

  select * into v_event from public.zaya_events e
   where e.id = p_event and e.status = 'published' and e.starts_at > now() for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_event.country_code <> 'GN' then raise exception 'DJOMY_COUNTRY_UNAVAILABLE'; end if;
  if v_event.reserved_count + p_quantity > v_event.capacity then raise exception 'EVENT_SOLD_OUT'; end if;
  v_subtotal := v_event.ticket_price_gnf * p_quantity;
  if v_subtotal <= 0 then raise exception 'EVENT_PAYMENT_NOT_REQUIRED'; end if;

  if v_code is not null and v_event.promo_code = v_code and v_event.promo_percent is not null
     and not exists (
       select 1 from public.event_promo_redemptions r where r.event_id = p_event and r.user_id = p_user
     ) then
    select count(*) into v_pending_promos
      from public.event_orders o
      join lateral (
        select e.status from public.event_order_events e where e.order_id = o.id order by e.id desc limit 1
      ) latest on latest.status = 'pending_payment'
     where o.event_id = p_event and o.promo_code = v_code;
    if v_event.promo_limit is null or
       (select count(*) from public.event_promo_redemptions r where r.event_id = p_event) + v_pending_promos < v_event.promo_limit then
      v_promo_valid := true;
      v_discount := floor(v_subtotal * v_event.promo_percent / 100.0)::bigint;
    end if;
  end if;

  v_reference := 'ZE-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));
  insert into public.event_orders(reference, idempotency_key, user_id, event_id, quantity, unit_price_gnf,
                                  subtotal_gnf, discount_gnf, total_gnf, promo_code)
  values (v_reference, gen_random_uuid(), p_user, p_event, p_quantity, v_event.ticket_price_gnf,
          v_subtotal, v_discount, v_subtotal - v_discount, case when v_promo_valid then v_code end)
  returning id into v_order;
  update public.zaya_events set reserved_count = reserved_count + p_quantity where id = p_event;
  insert into public.event_order_events(order_id, status, source, actor)
    values (v_order, 'pending_payment', 'djomy_sandbox', p_user);

  return jsonb_build_object(
    'order_id', v_order,
    'reference', v_reference,
    'quantity', p_quantity,
    'total_gnf', v_subtotal - v_discount,
    'country_code', v_event.country_code,
    'currency', 'GNF'
  );
end;
$$;

create function public.djomy_record_event_payment_attempt(
  p_reference text, p_status text, p_transaction_id text default null,
  p_checkout_url text default null, p_error_code text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_order public.event_orders;
  v_current_status text;
begin
  if p_status not in ('ready', 'failed', 'unknown') then raise exception 'INVALID_PAYMENT_ATTEMPT_STATUS'; end if;
  select * into v_order from public.event_orders where reference = p_reference for update;
  if not found then raise exception 'EVENT_ORDER_NOT_FOUND'; end if;
  if p_status = 'ready' and (p_checkout_url is null or p_checkout_url !~ '^https://[^[:space:]]+$') then
    raise exception 'INVALID_CHECKOUT_URL';
  end if;
  insert into public.event_payment_attempts(order_id, status, provider_transaction_id, checkout_url, error_code)
  values (v_order.id, p_status, p_transaction_id, p_checkout_url, left(p_error_code, 80));

  if p_status = 'failed' then
    select status into v_current_status from public.event_order_events
     where order_id = v_order.id order by id desc limit 1;
    if v_current_status = 'pending_payment' then
      insert into public.event_order_events(order_id, status, source, actor)
        values (v_order.id, 'failed', 'djomy_gateway', v_order.user_id);
      update public.zaya_events set reserved_count = greatest(0, reserved_count - v_order.quantity)
       where id = v_order.event_id;
    end if;
  end if;
end;
$$;

create function public.djomy_apply_event_payment_webhook(
  p_event_id uuid, p_event_type text, p_reference text, p_transaction_id text,
  p_provider_status text, p_paid_amount bigint, p_currency text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_order public.event_orders;
  v_current_status text;
  v_next_status text;
  v_accepted boolean := false;
  v_reason text;
begin
  if p_event_id is null or p_event_type not like 'payment.%' then raise exception 'INVALID_DJOMY_WEBHOOK'; end if;
  select * into v_order from public.event_orders where reference = p_reference for update;
  if not found then
    insert into public.event_payment_webhook_events(event_id, event_type, merchant_reference,
      provider_transaction_id, provider_status, paid_amount_gnf, currency, accepted, reason)
    values (p_event_id, p_event_type, p_reference, p_transaction_id, p_provider_status,
      p_paid_amount, p_currency, false, 'unknown_order') on conflict (event_id) do nothing;
    return jsonb_build_object('accepted', false, 'reason', 'unknown_order');
  end if;

  select status into v_current_status from public.event_order_events
   where order_id = v_order.id order by id desc limit 1;
  if exists (select 1 from public.event_payment_webhook_events where event_id = p_event_id) then
    return jsonb_build_object('accepted', true, 'duplicate', true);
  end if;

  if p_event_type = 'payment.success' and p_provider_status = 'SUCCESS' then
    if p_paid_amount is distinct from v_order.total_gnf or upper(coalesce(p_currency, '')) <> 'GNF' then
      v_reason := 'amount_or_currency_mismatch';
    elsif v_current_status <> 'pending_payment' then
      v_reason := 'order_not_pending';
    else
      v_next_status := 'paid';
      v_accepted := true;
    end if;
  elsif p_event_type = 'payment.refunded' then
    if v_current_status = 'paid' then v_next_status := 'refunded'; v_accepted := true;
    else v_reason := 'order_not_paid'; end if;
  elsif p_event_type = 'payment.cancelled' then
    if v_current_status = 'pending_payment' then v_next_status := 'cancelled'; v_accepted := true;
    else v_reason := 'order_not_pending'; end if;
  elsif p_event_type in ('payment.failed', 'payment.timeout') then
    if v_current_status = 'pending_payment' then v_next_status := 'failed'; v_accepted := true;
    else v_reason := 'order_not_pending'; end if;
  else
    v_accepted := true; -- created, redirected et pending ne modifient pas le statut d'ordre.
  end if;

  insert into public.event_payment_webhook_events(event_id, event_type, order_id, merchant_reference,
    provider_transaction_id, provider_status, paid_amount_gnf, currency, accepted, reason)
  values (p_event_id, p_event_type, v_order.id, p_reference, p_transaction_id, p_provider_status,
    p_paid_amount, upper(p_currency), v_accepted, v_reason);

  if v_next_status is not null then
    insert into public.event_order_events(order_id, status, source, actor)
      values (v_order.id, v_next_status, 'djomy_webhook', null);
    if v_next_status in ('failed', 'cancelled', 'refunded') then
      update public.zaya_events set reserved_count = greatest(0, reserved_count - v_order.quantity)
       where id = v_order.event_id;
    elsif v_next_status = 'paid' and v_order.promo_code is not null and v_order.discount_gnf > 0 then
      insert into public.event_promo_redemptions(event_id, order_id, user_id, code, discount_gnf)
      values (v_order.event_id, v_order.id, v_order.user_id, v_order.promo_code, v_order.discount_gnf);
    end if;
  end if;
  return jsonb_build_object('accepted', v_accepted, 'reason', v_reason, 'status', v_next_status);
end;
$$;

create function public.my_event_payment_status(p_reference text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_order public.event_orders;
  v_status text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_order from public.event_orders where reference = p_reference and user_id = auth.uid();
  if not found then raise exception 'EVENT_ORDER_NOT_FOUND'; end if;
  select status into v_status from public.event_order_events where order_id = v_order.id order by id desc limit 1;
  return jsonb_build_object('reference', v_order.reference, 'quantity', v_order.quantity, 'status', v_status);
end;
$$;

revoke execute on function public.djomy_create_event_payment_order(uuid, uuid, int, text),
  public.djomy_record_event_payment_attempt(text, text, text, text, text),
  public.djomy_apply_event_payment_webhook(uuid, text, text, text, text, bigint, text)
  from public, anon, authenticated;
grant execute on function public.djomy_create_event_payment_order(uuid, uuid, int, text),
  public.djomy_record_event_payment_attempt(text, text, text, text, text),
  public.djomy_apply_event_payment_webhook(uuid, text, text, text, text, bigint, text)
  to service_role;
revoke execute on function public.my_event_payment_status(text) from public, anon;
grant execute on function public.my_event_payment_status(text) to authenticated;
$m0112$;
    raise notice '0112_djomy_sandbox_event_tickets : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0117_djomy_paiement_securise.sql
do $zaya$
begin
  if to_regclass('public.event_payment_verifications') is not null and to_regprocedure('public.djomy_settle_event_payment(text,text,text,bigint,text,text,text,text)') is not null then
    raise notice '0117_djomy_paiement_securise : déjà présente, ignorée';
  else
    execute $m0117$
-- Billets payants Djomy (sandbox uniquement) : confirmation renforcée.
-- 1. Un billet n'est marqué payé que si la transaction Djomy est celle créée par le serveur ZAYA pour cette commande
--    (liaison commande ↔ transactionId enregistrée de serveur à serveur), et si Djomy confirme SUCCESS.
-- 2. Le webhook signé et la vérification à la demande du membre passent par la même fonction de règlement.
-- 3. Les commandes en attente expirent (places libérées) ; un paiement confirmé après expiration est repris s'il reste
--    des places, sinon signalé pour remboursement.
-- 4. Limites anti-abus : commandes en attente par membre, commandes par heure, fréquence des vérifications.
-- 5. Toutes les décisions sont journalisées (append-only) ; les anomalies sont consultables par la finance.
-- Aucun secret marchand n'est stocké en base, dans Git ou dans l'application.

insert into public.app_config (key, value, description, is_public) values
  ('event_payment_pending_minutes', '30'::jsonb,
   'Minutes pendant lesquelles une commande de billet en attente de paiement garde ses places (5 à 240).', false),
  ('event_payment_max_pending_per_user', '3'::jsonb,
   'Nombre maximal de commandes de billets en attente de paiement par membre (1 à 10).', false),
  ('event_payment_max_orders_per_hour', '10'::jsonb,
   'Nombre maximal de commandes de billets payants créées par un membre sur une heure glissante (1 à 50).', false)
on conflict (key) do nothing;

-- L'identifiant d'événement Djomy n'est pas garanti au format UUID : il est conservé tel quel (ou une empreinte du
-- corps signé à défaut). La table est vide tant que 0117 n'est pas en ligne.
alter table public.event_payment_webhook_events alter column event_id type text using event_id::text;
alter table public.event_payment_webhook_events
  add constraint event_payment_webhook_events_event_id_len check (char_length(event_id) between 1 and 128);
alter table public.event_payment_webhook_events add column api_status text;

-- Une seule transaction Djomy « prête » par commande : la liaison commande ↔ transaction est univoque.
create unique index event_payment_attempts_one_ready_idx on public.event_payment_attempts(order_id)
  where status = 'ready';

create table public.event_payment_verifications (
  id bigint generated always as identity primary key,
  order_id uuid references public.event_orders(id),
  merchant_reference text,
  source text not null check (source in ('webhook', 'member_check', 'expiry')),
  provider_transaction_id text,
  provider_status text,
  paid_amount_gnf bigint,
  currency text,
  outcome text not null,
  reason text,
  created_at timestamptz not null default now()
);
create index event_payment_verifications_order_idx on public.event_payment_verifications(order_id, id desc);
create index event_payment_verifications_reason_idx on public.event_payment_verifications(created_at desc)
  where reason is not null;
alter table public.event_payment_verifications enable row level security;
revoke all on public.event_payment_verifications from public, anon, authenticated;
create trigger event_payment_verifications_append_only before update or delete on public.event_payment_verifications
  for each row execute function public.forbid_change();

create function public.djomy_config_int(p_key text, p_default int, p_min int, p_max int) returns int
language sql stable security definer set search_path = public as $$
  select greatest(p_min, least(p_max, coalesce(
    (select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::int end
       from public.app_config where key = p_key),
    p_default)));
$$;

-- Dernier statut d'une commande (les statuts sont des événements append-only).
create function public.djomy_event_order_latest(p_order uuid, out status text, out source text, out created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select e.status, e.source, e.created_at from public.event_order_events e
   where e.order_id = p_order order by e.id desc limit 1;
$$;

-- Expire les commandes en attente trop anciennes d'un événement (appelée sous le verrou de l'événement).
-- skip locked : une commande en cours de règlement n'est jamais expirée en même temps.
create function public.djomy_expire_stale_event_orders(p_event uuid) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_minutes int := public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240);
  v_order public.event_orders;
  v_count int := 0;
begin
  for v_order in
    select o.* from public.event_orders o
     where o.event_id = p_event
       and o.created_at < now() - make_interval(mins => v_minutes)
       and (public.djomy_event_order_latest(o.id)).status = 'pending_payment'
     for update of o skip locked
  loop
    insert into public.event_order_events(order_id, status, source, actor)
      values (v_order.id, 'failed', 'payment_expired', null);
    update public.zaya_events set reserved_count = greatest(0, reserved_count - v_order.quantity)
     where id = v_order.event_id;
    insert into public.event_payment_verifications(order_id, merchant_reference, source, outcome, reason)
      values (v_order.id, v_order.reference, 'expiry', 'failed', 'pending_expired');
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function public.djomy_create_event_payment_order(
  p_user uuid, p_event uuid, p_quantity int, p_promo_code text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_event public.zaya_events;
  v_subtotal bigint;
  v_discount bigint := 0;
  v_promo_valid boolean := false;
  v_code text := nullif(upper(btrim(p_promo_code)), '');
  v_reference text;
  v_order uuid;
  v_pending_promos int := 0;
  v_minutes int := public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240);
  v_max_pending int := public.djomy_config_int('event_payment_max_pending_per_user', 3, 1, 10);
  v_max_hour int := public.djomy_config_int('event_payment_max_orders_per_hour', 10, 1, 50);
begin
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'event_ticket_payments_enabled'), false) is not true then
    raise exception 'EVENT_PAYMENT_NOT_CONFIGURED';
  end if;
  if p_user is null or not public.is_discoverable(p_user) then raise exception 'PROFILE_NOT_READY'; end if;
  if p_quantity is null or p_quantity not between 1 and 8 then raise exception 'INVALID_EVENT_QUANTITY'; end if;

  -- Sérialise les créations d'un même membre : les limites ci-dessous ne peuvent pas être contournées en parallèle.
  perform pg_advisory_xact_lock(hashtextextended('djomy_order:' || p_user::text, 0));
  if (select count(*) from public.event_orders o
       where o.user_id = p_user and o.created_at > now() - interval '1 hour'
         and exists (select 1 from public.event_order_events e where e.order_id = o.id and e.status = 'pending_payment')
     ) >= v_max_hour then
    raise exception 'EVENT_PAYMENT_RATE_LIMITED';
  end if;
  if (select count(*) from public.event_orders o
       where o.user_id = p_user and o.created_at > now() - make_interval(mins => v_minutes)
         and (public.djomy_event_order_latest(o.id)).status = 'pending_payment'
     ) >= v_max_pending then
    raise exception 'EVENT_PAYMENT_TOO_MANY_PENDING';
  end if;

  select * into v_event from public.zaya_events e
   where e.id = p_event and e.status = 'published' and e.starts_at > now() for update;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if v_event.country_code <> 'GN' then raise exception 'DJOMY_COUNTRY_UNAVAILABLE'; end if;
  perform public.djomy_expire_stale_event_orders(p_event);
  select * into v_event from public.zaya_events where id = p_event;
  if v_event.reserved_count + p_quantity > v_event.capacity then raise exception 'EVENT_SOLD_OUT'; end if;
  v_subtotal := v_event.ticket_price_gnf * p_quantity;
  if v_subtotal <= 0 then raise exception 'EVENT_PAYMENT_NOT_REQUIRED'; end if;

  if v_code is not null and v_event.promo_code = v_code and v_event.promo_percent is not null
     and not exists (
       select 1 from public.event_promo_redemptions r where r.event_id = p_event and r.user_id = p_user
     )
     -- Un seul code promo en attente par membre et par événement (sinon deux commandes réduites seraient payées).
     and not exists (
       select 1 from public.event_orders o
        where o.event_id = p_event and o.user_id = p_user and o.promo_code is not null
          and o.created_at > now() - make_interval(mins => v_minutes)
          and (public.djomy_event_order_latest(o.id)).status = 'pending_payment'
     ) then
    select count(*) into v_pending_promos
      from public.event_orders o
     where o.event_id = p_event and o.promo_code = v_code
       and o.created_at > now() - make_interval(mins => v_minutes)
       and (public.djomy_event_order_latest(o.id)).status = 'pending_payment';
    if v_event.promo_limit is null or
       (select count(*) from public.event_promo_redemptions r where r.event_id = p_event) + v_pending_promos < v_event.promo_limit then
      v_promo_valid := true;
      v_discount := floor(v_subtotal * v_event.promo_percent / 100.0)::bigint;
    end if;
  end if;
  if v_subtotal - v_discount <= 0 then raise exception 'EVENT_PAYMENT_NOT_REQUIRED'; end if;

  v_reference := 'ZE-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));
  insert into public.event_orders(reference, idempotency_key, user_id, event_id, quantity, unit_price_gnf,
                                  subtotal_gnf, discount_gnf, total_gnf, promo_code)
  values (v_reference, gen_random_uuid(), p_user, p_event, p_quantity, v_event.ticket_price_gnf,
          v_subtotal, v_discount, v_subtotal - v_discount, case when v_promo_valid then v_code end)
  returning id into v_order;
  update public.zaya_events set reserved_count = reserved_count + p_quantity where id = p_event;
  insert into public.event_order_events(order_id, status, source, actor)
    values (v_order, 'pending_payment', 'djomy_sandbox', p_user);

  return jsonb_build_object(
    'order_id', v_order,
    'reference', v_reference,
    'quantity', p_quantity,
    'total_gnf', v_subtotal - v_discount,
    'country_code', v_event.country_code,
    'currency', 'GNF',
    'expires_at', now() + make_interval(mins => v_minutes)
  );
end;
$$;

-- Le membre demande une vérification de son paiement : contrôle de propriété et de fréquence, puis le serveur
-- interroge Djomy avec la transaction liée à la commande (jamais une transaction fournie par le téléphone).
create function public.djomy_begin_member_payment_check(p_user uuid, p_reference text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_order public.event_orders;
  v_latest record;
  v_transaction text;
  v_checkable boolean;
begin
  if p_user is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_order from public.event_orders where reference = p_reference and user_id = p_user;
  if not found then raise exception 'EVENT_ORDER_NOT_FOUND'; end if;
  select * into v_latest from public.djomy_event_order_latest(v_order.id);
  select provider_transaction_id into v_transaction from public.event_payment_attempts
   where order_id = v_order.id and status = 'ready';
  v_checkable := v_transaction is not null and (
    v_latest.status = 'pending_payment'
    or (v_latest.status = 'failed' and v_latest.source = 'payment_expired' and v_latest.created_at > now() - interval '7 days')
  );
  if v_checkable then
    if exists (select 1 from public.event_payment_verifications
                where order_id = v_order.id and source = 'member_check' and created_at > now() - interval '5 seconds') then
      raise exception 'PAYMENT_CHECK_TOO_SOON';
    end if;
    if (select count(*) from public.event_payment_verifications
         where order_id = v_order.id and source = 'member_check') >= 60 then
      raise exception 'PAYMENT_CHECK_LIMIT';
    end if;
    insert into public.event_payment_verifications(order_id, merchant_reference, source, provider_transaction_id, outcome)
      values (v_order.id, v_order.reference, 'member_check', v_transaction, 'requested');
  end if;
  return jsonb_build_object('reference', v_order.reference, 'quantity', v_order.quantity,
    'status', v_latest.status, 'checkable', v_checkable, 'transaction_id', case when v_checkable then v_transaction end);
end;
$$;

-- Règlement unique : webhook signé ou vérification à la demande, toujours avec le statut lu chez Djomy.
create function public.djomy_settle_event_payment(
  p_reference text, p_transaction_id text, p_provider_status text, p_paid_amount bigint, p_currency text,
  p_source text, p_event_id text default null, p_event_type text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_order public.event_orders;
  v_order_id uuid;
  v_latest record;
  v_bound text;
  v_status text := upper(coalesce(p_provider_status, ''));
  v_currency text := upper(nullif(btrim(p_currency), ''));
  v_type text := coalesce(p_event_type, '');
  v_next text;
  v_accepted boolean := false;
  v_reason text;
  v_event public.zaya_events;
begin
  if p_source not in ('webhook', 'member_check') then raise exception 'INVALID_PAYMENT_SOURCE'; end if;
  if p_source = 'webhook' and (p_event_id is null or v_type not like 'payment.%') then
    raise exception 'INVALID_DJOMY_WEBHOOK';
  end if;

  if p_reference is not null and p_reference ~ '^ZE-[0-9A-F]{16}$' then
    select id into v_order_id from public.event_orders where reference = p_reference;
  end if;
  if v_order_id is null and p_transaction_id is not null then
    select order_id into v_order_id from public.event_payment_attempts
     where provider_transaction_id = p_transaction_id and status = 'ready';
  end if;
  if v_order_id is not null then
    select * into v_order from public.event_orders where id = v_order_id for update;
  end if;

  if v_order_id is null then
    if p_event_id is not null then
      insert into public.event_payment_webhook_events(event_id, event_type, merchant_reference,
        provider_transaction_id, provider_status, paid_amount_gnf, currency, accepted, reason, api_status)
      values (p_event_id, v_type, left(p_reference, 80), left(p_transaction_id, 80), left(v_status, 40),
        p_paid_amount, left(v_currency, 16), false, 'unknown_order', left(v_status, 40))
      on conflict (event_id) do nothing;
    end if;
    insert into public.event_payment_verifications(merchant_reference, source, provider_transaction_id,
      provider_status, paid_amount_gnf, currency, outcome, reason)
    values (left(p_reference, 80), p_source, left(p_transaction_id, 80), left(v_status, 40), p_paid_amount,
      left(v_currency, 16), 'unchanged', 'unknown_order');
    return jsonb_build_object('accepted', false, 'reason', 'unknown_order');
  end if;

  if p_event_id is not null and exists (select 1 from public.event_payment_webhook_events where event_id = p_event_id) then
    return jsonb_build_object('accepted', true, 'duplicate', true);
  end if;

  select * into v_latest from public.djomy_event_order_latest(v_order.id);
  select provider_transaction_id into v_bound from public.event_payment_attempts
   where order_id = v_order.id and status = 'ready';

  if v_bound is null then
    v_reason := 'transaction_not_bound';
  elsif p_transaction_id is distinct from v_bound then
    v_reason := 'transaction_mismatch';
  elsif p_source = 'webhook' and v_type = 'payment.refunded' then
    if v_latest.status = 'paid' then v_next := 'refunded'; v_accepted := true;
    else v_reason := 'order_not_paid'; end if;
  elsif v_status = 'SUCCESS' then
    if p_paid_amount is not null and p_paid_amount < v_order.total_gnf then
      v_reason := 'amount_mismatch';
    elsif v_currency is not null and v_currency <> 'GNF' then
      v_reason := 'currency_mismatch';
    elsif v_latest.status = 'paid' then
      v_accepted := true; v_reason := 'already_paid';
    elsif v_latest.status = 'pending_payment' then
      v_next := 'paid'; v_accepted := true;
    elsif v_latest.status = 'failed' and v_latest.source = 'payment_expired' then
      -- Payé après expiration : reprise si l'événement a encore la place, sinon remboursement à traiter.
      select * into v_event from public.zaya_events where id = v_order.event_id for update;
      if v_event.status = 'published' and v_event.reserved_count + v_order.quantity <= v_event.capacity then
        update public.zaya_events set reserved_count = reserved_count + v_order.quantity where id = v_order.event_id;
        v_next := 'paid'; v_accepted := true; v_reason := 'paid_after_expiry';
      else
        v_reason := 'paid_after_expiry_needs_refund';
      end if;
    else
      v_reason := 'paid_but_order_' || v_latest.status || '_needs_refund';
    end if;
  elsif v_status in ('FAILED', 'CANCELLED')
        or (p_source = 'webhook' and v_type in ('payment.failed', 'payment.cancelled', 'payment.timeout')) then
    if v_latest.status = 'pending_payment' then
      v_next := case when v_status = 'CANCELLED' or v_type = 'payment.cancelled' then 'cancelled' else 'failed' end;
      v_accepted := true;
    else
      v_accepted := true; v_reason := 'order_not_pending';
    end if;
  else
    v_accepted := true; -- CREATED, PENDING, REDIRECTED… : aucun changement.
  end if;

  if p_event_id is not null then
    insert into public.event_payment_webhook_events(event_id, event_type, order_id, merchant_reference,
      provider_transaction_id, provider_status, paid_amount_gnf, currency, accepted, reason, api_status)
    values (p_event_id, v_type, v_order.id, v_order.reference, left(p_transaction_id, 80), left(v_status, 40),
      p_paid_amount, left(v_currency, 16), v_accepted, v_reason, left(v_status, 40));
  end if;
  insert into public.event_payment_verifications(order_id, merchant_reference, source, provider_transaction_id,
    provider_status, paid_amount_gnf, currency, outcome, reason)
  values (v_order.id, v_order.reference, p_source, left(p_transaction_id, 80), left(v_status, 40), p_paid_amount,
    left(v_currency, 16), coalesce(v_next, 'unchanged'), v_reason);

  if v_next is not null then
    insert into public.event_order_events(order_id, status, source, actor)
      values (v_order.id, v_next, case when p_source = 'webhook' then 'djomy_webhook' else 'djomy_api_check' end, null);
    if v_next in ('failed', 'cancelled', 'refunded') then
      update public.zaya_events set reserved_count = greatest(0, reserved_count - v_order.quantity)
       where id = v_order.event_id;
    elsif v_next = 'paid' and v_order.promo_code is not null and v_order.discount_gnf > 0 then
      insert into public.event_promo_redemptions(event_id, order_id, user_id, code, discount_gnf)
      values (v_order.event_id, v_order.id, v_order.user_id, v_order.promo_code, v_order.discount_gnf)
      on conflict do nothing;
    end if;
  end if;
  return jsonb_build_object('accepted', v_accepted, 'reason', v_reason,
    'status', coalesce(v_next, v_latest.status), 'reference', v_order.reference, 'quantity', v_order.quantity);
end;
$$;

-- L'ancienne fonction faisait confiance au seul contenu du webhook : retirée.
drop function public.djomy_apply_event_payment_webhook(uuid, text, text, text, text, bigint, text);

-- Statut lu par le membre : une commande en attente expirée apparaît comme échouée.
create or replace function public.my_event_payment_status(p_reference text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_order public.event_orders;
  v_status text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_order from public.event_orders where reference = p_reference and user_id = auth.uid();
  if not found then raise exception 'EVENT_ORDER_NOT_FOUND'; end if;
  v_status := (public.djomy_event_order_latest(v_order.id)).status;
  if v_status = 'pending_payment'
     and v_order.created_at < now() - make_interval(mins => public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240)) then
    v_status := 'expired';
  end if;
  return jsonb_build_object('reference', v_order.reference, 'quantity', v_order.quantity, 'status', v_status);
end;
$$;

-- Anomalies de paiement (montant, transaction, paiement après annulation…) pour la finance.
create function public.admin_event_payment_anomalies(p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin', 'finance']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
      select v.id, v.merchant_reference, v.source, v.provider_transaction_id, v.provider_status,
             v.paid_amount_gnf, v.currency, v.outcome, v.reason, v.created_at, o.total_gnf, o.user_id
        from public.event_payment_verifications v
        left join public.event_orders o on o.id = v.order_id
       where v.reason is not null and v.reason not in ('already_paid', 'pending_expired', 'order_not_pending')
       order by v.created_at desc
       limit greatest(1, least(coalesce(p_limit, 100), 200))
    ) x
  ), '[]'::jsonb);
end;
$$;

revoke execute on function public.djomy_config_int(text, int, int, int),
  public.djomy_event_order_latest(uuid),
  public.djomy_expire_stale_event_orders(uuid),
  public.djomy_create_event_payment_order(uuid, uuid, int, text),
  public.djomy_begin_member_payment_check(uuid, text),
  public.djomy_settle_event_payment(text, text, text, bigint, text, text, text, text)
  from public, anon, authenticated;
grant execute on function public.djomy_expire_stale_event_orders(uuid),
  public.djomy_create_event_payment_order(uuid, uuid, int, text),
  public.djomy_begin_member_payment_check(uuid, text),
  public.djomy_settle_event_payment(text, text, text, bigint, text, text, text, text)
  to service_role;
revoke execute on function public.my_event_payment_status(text) from public, anon;
grant execute on function public.my_event_payment_status(text) to authenticated;
revoke execute on function public.admin_event_payment_anomalies(int) from public, anon;
grant execute on function public.admin_event_payment_anomalies(int) to authenticated;
$m0117$;
    raise notice '0117_djomy_paiement_securise : appliquée';
  end if;
end $zaya$;

commit;
