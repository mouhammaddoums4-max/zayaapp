-- ZAYA — MISE À JOUR : migration 0112 (paiement sandbox Djomy des billets avec webhook signe).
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
  if to_regclass('public.event_payment_attempts') is not null and to_regprocedure('public.djomy_apply_event_payment_webhook(uuid,text,text,text,text,bigint,text)') is not null then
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

commit;
