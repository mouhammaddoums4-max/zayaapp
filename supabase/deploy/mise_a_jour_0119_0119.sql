-- ZAYA — MISE À JOUR : migration 0119 (achat Premium par Djomy sandbox, Premium accorde apres confirmation Djomy).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.djomy_settle_event_payment(text,text,text,bigint,text,text,text,text)') is null then raise exception 'La mise a jour 0112-0117 (paiement Djomy des billets) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0119_djomy_premium_sandbox.sql
do $zaya$
begin
  if to_regprocedure('public.djomy_settle_premium_payment(text,text,text,bigint,text,text,text,text)') is not null then
    raise notice '0119_djomy_premium_sandbox : déjà présente, ignorée';
  else
    execute $m0119$
-- Achat Premium par Djomy (SANDBOX uniquement), demandé par le propriétaire le 01/12/2026.
-- Même circuit que les billets (0117) : commande calculée par le serveur depuis premium_plans, transaction Djomy liée
-- de serveur à serveur, Premium accordé seulement si Djomy confirme SUCCESS pour CETTE transaction avec le bon montant
-- et la devise GNF. Le socle financier existant est réutilisé : transactions + transaction_events (historique
-- append-only), premium_grants (source 'purchase', transaction obligatoire) + premium_events (append-only).
-- Le Boost reste fermé : aucun effet de visibilité n'existe encore et sa durée n'est pas décidée (C27).

insert into public.app_config (key, value, description, is_public) values
  ('premium_payments_enabled', 'true'::jsonb,
   'Active l’achat Premium par Djomy SANDBOX (paiement d’essai, aucun débit réel).', true)
on conflict (key) do nothing;

alter table public.event_payment_verifications
  add column payment_transaction_id uuid references public.transactions(id);
create index event_payment_verifications_tx_idx on public.event_payment_verifications(payment_transaction_id, id desc)
  where payment_transaction_id is not null;

-- Une transaction Djomy ne paie qu'une commande, et une commande n'accorde Premium qu'une fois.
create unique index transactions_provider_ref_idx on public.transactions(provider, provider_ref)
  where provider_ref is not null;
create unique index premium_grants_purchase_tx_idx on public.premium_grants(transaction_id)
  where transaction_id is not null;

-- Statut présenté à l'application (mêmes mots que pour les billets).
create function public.djomy_premium_client_status(p_tx public.transactions) returns text
language sql stable security definer set search_path = public as $$
  select case
    when p_tx.status = 'confirmed' then 'paid'
    when p_tx.status in ('pending', 'processing')
         and p_tx.created_at < now() - make_interval(mins => public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240))
      then 'expired'
    when p_tx.status in ('pending', 'processing') then 'pending_payment'
    when p_tx.status = 'failed' and p_tx.failure_reason = 'payment_expired' then 'expired'
    else p_tx.status::text
  end;
$$;

-- Passe en échec les commandes Premium en attente trop anciennes d'un membre (aucune place à libérer ici).
create function public.djomy_expire_stale_premium_orders(p_user uuid) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
  v_count int := 0;
begin
  for v_tx in
    select t.* from public.transactions t
     where t.user_id = p_user and t.service = 'premium' and t.provider = 'djomy_sandbox' and t.status = 'pending'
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

create function public.djomy_create_premium_order(p_user uuid, p_plan text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_plan public.premium_plans;
  v_reference text;
  v_tx uuid;
  v_minutes int := public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240);
  v_max_pending int := public.djomy_config_int('event_payment_max_pending_per_user', 3, 1, 10);
  v_max_hour int := public.djomy_config_int('event_payment_max_orders_per_hour', 10, 1, 50);
begin
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'premium_payments_enabled'), false) is not true then
    raise exception 'PREMIUM_PAYMENT_NOT_CONFIGURED';
  end if;
  if p_user is null or not exists (select 1 from public.profiles where id = p_user and status = 'active') then
    raise exception 'PROFILE_NOT_READY';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('djomy_premium:' || p_user::text, 0));
  perform public.djomy_expire_stale_premium_orders(p_user);
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'premium' and provider = 'djomy_sandbox'
         and created_at > now() - interval '1 hour') >= v_max_hour then
    raise exception 'EVENT_PAYMENT_RATE_LIMITED';
  end if;
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'premium' and provider = 'djomy_sandbox' and status = 'pending') >= v_max_pending then
    raise exception 'EVENT_PAYMENT_TOO_MANY_PENDING';
  end if;

  select * into v_plan from public.premium_plans
   where code = p_plan and active and price_gnf is not null and price_gnf > 0;
  if not found then raise exception 'PREMIUM_PLAN_NOT_FOUND'; end if;

  v_reference := 'ZP-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));
  insert into public.transactions(reference, user_id, service, order_ref, amount, currency, method, provider, status,
                                  idempotency_key)
  values (v_reference, p_user, 'premium', v_plan.code, v_plan.price_gnf, 'GNF', 'djomy_gateway', 'djomy_sandbox', 'pending',
          gen_random_uuid()::text)
  returning id into v_tx;
  insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
    values (v_tx, null, 'pending', 'djomy_sandbox', p_user);

  return jsonb_build_object(
    'reference', v_reference,
    'plan_code', v_plan.code,
    'duration_days', v_plan.duration_days,
    'total_gnf', v_plan.price_gnf::bigint,
    'currency', 'GNF',
    'expires_at', now() + make_interval(mins => v_minutes)
  );
end;
$$;

-- Lie la transaction Djomy à la commande (une seule fois) ou enregistre l'échec de création chez Djomy.
create function public.djomy_record_premium_attempt(
  p_reference text, p_status text, p_transaction_id text default null, p_error_code text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
begin
  if p_status not in ('ready', 'failed', 'unknown') then raise exception 'INVALID_PAYMENT_ATTEMPT_STATUS'; end if;
  select * into v_tx from public.transactions
   where reference = p_reference and service = 'premium' and provider = 'djomy_sandbox' for update;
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

create function public.djomy_begin_premium_check(p_user uuid, p_reference text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
  v_checkable boolean;
begin
  if p_user is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_tx from public.transactions
   where reference = p_reference and user_id = p_user and service = 'premium' and provider = 'djomy_sandbox';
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

create function public.djomy_settle_premium_payment(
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
begin
  if p_source not in ('webhook', 'member_check') then raise exception 'INVALID_PAYMENT_SOURCE'; end if;
  if p_source = 'webhook' and (p_event_id is null or v_type not like 'payment.%') then raise exception 'INVALID_DJOMY_WEBHOOK'; end if;

  if p_reference is not null and p_reference ~ '^ZP-[0-9A-F]{16}$' then
    select id into v_tx_id from public.transactions where reference = p_reference and service = 'premium';
  end if;
  if v_tx_id is null and p_transaction_id is not null then
    select id into v_tx_id from public.transactions
     where provider = 'djomy_sandbox' and provider_ref = p_transaction_id and service = 'premium';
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

    if v_next = 'confirmed' then
      select * into v_plan from public.premium_plans where code = v_tx.order_ref;
      -- Un Premium encore actif est prolongé : la nouvelle période commence à sa fin.
      v_start := greatest(now(), coalesce((select max(g.ends_at) from public.premium_grants g
                                            where g.user_id = v_tx.user_id and g.status = 'active' and g.ends_at > now()), now()));
      v_end := v_start + make_interval(days => v_plan.duration_days);
      insert into public.premium_grants(user_id, source, status, starts_at, ends_at, transaction_id, reason, origin)
      values (v_tx.user_id, 'purchase', 'active', v_start, v_end, v_tx.id, 'Achat Djomy sandbox ' || v_tx.reference, 'djomy_sandbox')
      returning id into v_grant;
      insert into public.premium_events(grant_id, user_id, action, actor, new_starts_at, new_ends_at, new_status,
        reason, origin, transaction_id)
      values (v_grant, v_tx.user_id, 'granted', null, v_start, v_end, 'active', 'Achat Djomy sandbox', 'djomy_sandbox', v_tx.id);
    elsif v_next = 'refunded' then
      for v_grant in select id from public.premium_grants where transaction_id = v_tx.id and status = 'active' loop
        update public.premium_grants set status = 'revoked', revoked_at = now() where id = v_grant;
        insert into public.premium_events(grant_id, user_id, action, actor, old_status, new_status, reason, origin,
          transaction_id)
        values (v_grant, v_tx.user_id, 'revoked', null, 'active', 'revoked', 'Remboursement Djomy', 'djomy_sandbox', v_tx.id);
      end loop;
    end if;
  end if;

  return jsonb_build_object('accepted', v_accepted, 'reason', v_reason, 'reference', v_tx.reference,
    'status', case when v_next is not null then
                case v_next when 'confirmed' then 'paid' else v_next::text end
              else public.djomy_premium_client_status(v_tx) end);
end;
$$;

create function public.my_premium_payment_status(p_reference text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_tx public.transactions;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_tx from public.transactions
   where reference = p_reference and user_id = auth.uid() and service = 'premium';
  if not found then raise exception 'PREMIUM_ORDER_NOT_FOUND'; end if;
  return jsonb_build_object('reference', v_tx.reference, 'plan_code', v_tx.order_ref,
    'status', public.djomy_premium_client_status(v_tx));
end;
$$;

revoke execute on function public.djomy_premium_client_status(public.transactions),
  public.djomy_expire_stale_premium_orders(uuid),
  public.djomy_create_premium_order(uuid, text),
  public.djomy_record_premium_attempt(text, text, text, text),
  public.djomy_begin_premium_check(uuid, text),
  public.djomy_settle_premium_payment(text, text, text, bigint, text, text, text, text)
  from public, anon, authenticated;
grant execute on function public.djomy_create_premium_order(uuid, text),
  public.djomy_record_premium_attempt(text, text, text, text),
  public.djomy_begin_premium_check(uuid, text),
  public.djomy_settle_premium_payment(text, text, text, bigint, text, text, text, text)
  to service_role;
revoke execute on function public.my_premium_payment_status(text) from public, anon;
grant execute on function public.my_premium_payment_status(text) to authenticated;
$m0119$;
    raise notice '0119_djomy_premium_sandbox : appliquée';
  end if;
end $zaya$;

commit;
