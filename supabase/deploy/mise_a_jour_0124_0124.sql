-- ZAYA — MISE À JOUR : migration 0124 (achat de credits par Djomy sandbox, Boost paye en credits).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.profile_boosts') is null then raise exception 'La mise a jour 0122 (Boost Djomy) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0124_credits_djomy.sql
do $zaya$
begin
  if to_regclass('public.credit_ledger') is not null and to_regprocedure('public.credit_store()') is not null then
    raise notice '0124_credits_djomy : déjà présente, ignorée';
  else
    execute $m0124$
-- Achat de crédits par Djomy (SANDBOX uniquement) et dépense des crédits pour un Boost.
-- Décisions du propriétaire (02/12/2026) : packs 1 crédit = 5 000 GNF ; 5 crédits = 22 500 GNF (mis en avant,
-- prix barré 25 000) ; 10 crédits = 40 000 GNF (prix barré 50 000) ; un Boost coûte 1 crédit ; les crédits ne servent
-- qu'au Boost pour l'instant. Packs administrables (table credit_packs), jamais codés dans l'application.
-- Même circuit que Premium/Boost (0119/0122) : références ZC-, transaction Djomy liée une seule fois, crédits portés
-- au registre append-only credit_ledger seulement après confirmation de Djomy.

insert into public.app_config (key, value, description, is_public) values
  ('credit_payments_enabled', 'true'::jsonb,
   'Active l’achat de crédits par Djomy SANDBOX (paiement d’essai, aucun débit réel).', true),
  ('credit_cost_boost', '1'::jsonb, 'Nombre de crédits dépensés pour lancer un Boost (décision du 02/12/2026).', true)
on conflict (key) do nothing;

create table public.credit_packs (
  code text primary key check (code ~ '^[a-z0-9_]{2,30}$'),
  credits int not null check (credits between 1 and 1000),
  price_gnf bigint not null check (price_gnf > 0),
  compare_at_gnf bigint check (compare_at_gnf is null or compare_at_gnf > price_gnf),
  featured boolean not null default false,
  position int not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.credit_packs enable row level security;
create policy credit_packs_read on public.credit_packs for select to anon, authenticated using (active);
create policy credit_packs_staff on public.credit_packs for all to authenticated
  using (public.auth_is_staff(array['super_admin', 'admin', 'finance']::public.staff_role[]))
  with check (public.auth_is_staff(array['super_admin', 'admin', 'finance']::public.staff_role[]));
insert into public.credit_packs (code, credits, price_gnf, compare_at_gnf, featured, position) values
  ('pack_1', 1, 5000, null, false, 1),
  ('pack_5', 5, 22500, 25000, true, 2),
  ('pack_10', 10, 40000, 50000, false, 3)
on conflict (code) do nothing;

-- Registre des crédits : chaque mouvement est une ligne, jamais modifiée ; le solde est la somme.
create table public.credit_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id),
  delta int not null check (delta <> 0),
  reason text not null check (reason in ('purchase', 'spend_boost', 'refund', 'admin')),
  transaction_id uuid references public.transactions(id),
  boost_id uuid references public.profile_boosts(id),
  created_at timestamptz not null default now(),
  check ((reason = 'purchase' and transaction_id is not null and delta > 0)
      or (reason = 'spend_boost' and boost_id is not null and delta < 0)
      or reason in ('refund', 'admin'))
);
create index credit_ledger_user_idx on public.credit_ledger(user_id, id desc);
create unique index credit_ledger_purchase_idx on public.credit_ledger(transaction_id) where reason = 'purchase';
create unique index credit_ledger_refund_idx on public.credit_ledger(transaction_id) where reason = 'refund';
alter table public.credit_ledger enable row level security;
revoke all on public.credit_ledger from public, anon, authenticated;
create trigger credit_ledger_append_only before update or delete on public.credit_ledger
  for each row execute function public.forbid_change();

-- Un Boost peut désormais venir d'un achat Djomy (transaction) ou d'une dépense de crédits (sans transaction).
alter table public.profile_boosts alter column transaction_id drop not null;
alter table public.profile_boosts add column source text not null default 'purchase'
  check (source in ('purchase', 'credits'));
alter table public.profile_boosts add constraint profile_boosts_source_tx_check
  check ((source = 'purchase' and transaction_id is not null) or (source = 'credits' and transaction_id is null));

alter table public.transactions drop constraint transactions_service_check;
alter table public.transactions add constraint transactions_service_check
  check (service in ('premium', 'boost', 'shop', 'event', 'counsel', 'credits'));

create function public.credit_balance(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(delta), 0)::int from public.credit_ledger where user_id = p_user;
$$;

-- Boutique de crédits du membre connecté (contrat partagé avec l'écran « Rechargez vos crédits »).
create function public.credit_store() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'enabled', coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'credit_payments_enabled'), false)
               and exists (select 1 from public.credit_packs where active),
    'balance', greatest(0, public.credit_balance(auth.uid())),
    'packs', coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'credits', p.credits, 'price_gnf', p.price_gnf,
                         'compare_at_gnf', p.compare_at_gnf, 'featured', p.featured) order by p.position, p.code)
                       from public.credit_packs p where p.active), '[]'::jsonb),
    'uses', jsonb_build_array(jsonb_build_object('code', 'boost',
              'cost', public.djomy_config_int('credit_cost_boost', 1, 1, 100)))
  );
$$;

create function public.djomy_create_credit_order(p_user uuid, p_pack text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_pack public.credit_packs;
  v_reference text;
  v_tx uuid;
  v_max_pending int := public.djomy_config_int('event_payment_max_pending_per_user', 3, 1, 10);
  v_max_hour int := public.djomy_config_int('event_payment_max_orders_per_hour', 10, 1, 50);
begin
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'credit_payments_enabled'), false) is not true then
    raise exception 'CREDIT_PAYMENT_NOT_CONFIGURED';
  end if;
  if p_user is null or not exists (select 1 from public.profiles where id = p_user and status = 'active') then
    raise exception 'PROFILE_NOT_READY';
  end if;
  select * into v_pack from public.credit_packs where code = p_pack and active;
  if not found then raise exception 'CREDIT_PACK_NOT_FOUND'; end if;

  perform pg_advisory_xact_lock(hashtextextended('djomy_premium:' || p_user::text, 0));
  perform public.djomy_expire_stale_premium_orders(p_user);
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'credits' and provider = 'djomy_sandbox'
         and created_at > now() - interval '1 hour') >= v_max_hour then
    raise exception 'EVENT_PAYMENT_RATE_LIMITED';
  end if;
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'credits' and provider = 'djomy_sandbox' and status = 'pending') >= v_max_pending then
    raise exception 'EVENT_PAYMENT_TOO_MANY_PENDING';
  end if;

  v_reference := 'ZC-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));
  -- Nombre de crédits figé sur la commande : un changement de pack ultérieur ne modifie pas un achat en cours.
  insert into public.transactions(reference, user_id, service, order_ref, amount, currency, method, provider, status,
                                  idempotency_key)
  values (v_reference, p_user, 'credits', 'credits:' || v_pack.code || ':' || v_pack.credits, v_pack.price_gnf, 'GNF',
          'djomy_gateway', 'djomy_sandbox', 'pending', gen_random_uuid()::text)
  returning id into v_tx;
  insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
    values (v_tx, null, 'pending', 'djomy_sandbox', p_user);

  return jsonb_build_object('reference', v_reference, 'pack_code', v_pack.code, 'credits', v_pack.credits,
    'total_gnf', v_pack.price_gnf, 'currency', 'GNF',
    'expires_at', now() + make_interval(mins => public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240)));
end;
$$;

-- Dépense de crédits par le membre connecté (d'abord : lancer un Boost). Solde vérifié sous verrou, aucun découvert.
create function public.spend_credits(p_use text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_cost int := public.djomy_config_int('credit_cost_boost', 1, 1, 100);
  v_minutes int := public.djomy_config_int('boost_duration_minutes', 60, 10, 1440);
  v_start timestamptz;
  v_end timestamptz;
  v_boost uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_use is distinct from 'boost' then raise exception 'CREDIT_USE_UNKNOWN'; end if;
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'boost_offer_enabled'), false) is not true then
    raise exception 'BOOST_NOT_AVAILABLE';
  end if;
  if not public.is_discoverable(v_me) then raise exception 'PROFILE_NOT_READY'; end if;
  perform pg_advisory_xact_lock(hashtextextended('credits:' || v_me::text, 0));
  if public.credit_balance(v_me) < v_cost then raise exception 'CREDIT_INSUFFICIENT'; end if;

  v_start := greatest(now(), coalesce((select max(b.ends_at) from public.profile_boosts b
                                        where b.user_id = v_me and b.status = 'active' and b.ends_at > now()), now()));
  v_end := v_start + make_interval(mins => v_minutes);
  insert into public.profile_boosts(user_id, transaction_id, starts_at, ends_at, source)
    values (v_me, null, v_start, v_end, 'credits') returning id into v_boost;
  insert into public.credit_ledger(user_id, delta, reason, boost_id) values (v_me, -v_cost, 'spend_boost', v_boost);
  return jsonb_build_object('use', 'boost', 'boost_ends_at', v_end, 'balance', public.credit_balance(v_me));
end;
$$;

-- ───────────── Paiement : les fonctions communes Premium/Boost acceptent aussi les crédits (ZC-).

create or replace function public.djomy_expire_stale_premium_orders(p_user uuid) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
  v_count int := 0;
begin
  for v_tx in
    select t.* from public.transactions t
     where t.user_id = p_user and t.service in ('premium', 'boost', 'credits') and t.provider = 'djomy_sandbox'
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
   where reference = p_reference and service in ('premium', 'boost', 'credits') and provider = 'djomy_sandbox' for update;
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
   where reference = p_reference and user_id = p_user and service in ('premium', 'boost', 'credits')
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
   where reference = p_reference and user_id = auth.uid() and service in ('premium', 'boost', 'credits');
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

  if p_reference is not null and p_reference ~ '^Z[PBC]-[0-9A-F]{16}$' then
    select id into v_tx_id from public.transactions
     where reference = p_reference and service in ('premium', 'boost', 'credits');
  end if;
  if v_tx_id is null and p_transaction_id is not null then
    select id into v_tx_id from public.transactions
     where provider = 'djomy_sandbox' and provider_ref = p_transaction_id and service in ('premium', 'boost', 'credits');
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

revoke execute on function public.credit_balance(uuid), public.djomy_create_credit_order(uuid, text)
  from public, anon, authenticated;
grant execute on function public.djomy_create_credit_order(uuid, text) to service_role;
revoke execute on function public.credit_store(), public.spend_credits(text) from public, anon;
grant execute on function public.credit_store(), public.spend_credits(text) to authenticated;
$m0124$;
    raise notice '0124_credits_djomy : appliquée';
  end if;
end $zaya$;

commit;
