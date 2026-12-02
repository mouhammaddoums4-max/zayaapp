-- ZAYA — MISE À JOUR : migration 0122 (achat Boost par Djomy sandbox, profils boostes en tete de Decouvrir).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.djomy_settle_premium_payment(text,text,text,bigint,text,text,text,text)') is null then raise exception 'La mise a jour 0119 (achat Premium Djomy) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0122_djomy_boost_sandbox.sql
do $zaya$
begin
  if to_regclass('public.profile_boosts') is not null and to_regprocedure('public.djomy_create_boost_order(uuid)') is not null then
    raise notice '0122_djomy_boost_sandbox : déjà présente, ignorée';
  else
    execute $m0122$
-- Achat Boost par Djomy (SANDBOX uniquement), demandé par le propriétaire le 02/12/2026
-- (« active le bouton boost aussi, paiement par essai sandbox »).
-- Même circuit que Premium (0119) : prix lu dans app_config.boost_offer_price_gnf, transaction Djomy liée une seule fois,
-- Boost activé seulement si Djomy confirme SUCCESS pour cette transaction (montant >= prix, devise GNF).
-- Effet : pendant le Boost, le profil passe en tête des fils Découvrir (discovery_feed, discovery_feed_nearby), sans
-- jamais contourner les filtres réciproques, les blocages, l'incognito ni l'historique (seul l'ORDER BY change).
-- Durée : PROVISOIRE (décision C27 non tranchée) → app_config.boost_duration_minutes, 60 par défaut, figée sur la
-- commande au moment de l'achat.

insert into public.app_config (key, value, description, is_public) values
  ('boost_payments_enabled', 'true'::jsonb,
   'Active l’achat Boost par Djomy SANDBOX (paiement d’essai, aucun débit réel).', true),
  ('boost_duration_minutes', '60'::jsonb,
   'PROVISOIRE (C27, à confirmer) : durée d’un Boost acheté, en minutes (10 à 1440).', true)
on conflict (key) do nothing;

create table public.profile_boosts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  transaction_id uuid not null unique references public.transactions(id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'active' check (status in ('active', 'revoked')),
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index profile_boosts_user_idx on public.profile_boosts(user_id, ends_at desc);
alter table public.profile_boosts enable row level security;
revoke all on public.profile_boosts from public, anon, authenticated;

create function public.is_boosted(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profile_boosts b
     where b.user_id = p_user and b.status = 'active' and b.starts_at <= now() and b.ends_at > now()
  );
$$;

-- Boost du membre connecté (fin du Boost en cours ou programmé).
create function public.my_boost_status() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'active', public.is_boosted(auth.uid()),
    'ends_at', (select max(b.ends_at) from public.profile_boosts b
                 where b.user_id = auth.uid() and b.status = 'active' and b.ends_at > now())
  );
$$;

-- ───────────── Paiement : les fonctions Premium (0119) deviennent communes à Premium (ZP-) et Boost (ZB-).

create or replace function public.djomy_expire_stale_premium_orders(p_user uuid) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_tx public.transactions;
  v_count int := 0;
begin
  for v_tx in
    select t.* from public.transactions t
     where t.user_id = p_user and t.service in ('premium', 'boost') and t.provider = 'djomy_sandbox' and t.status = 'pending'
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

create function public.djomy_create_boost_order(p_user uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_price bigint;
  v_minutes int := public.djomy_config_int('boost_duration_minutes', 60, 10, 1440);
  v_reference text;
  v_tx uuid;
  v_max_pending int := public.djomy_config_int('event_payment_max_pending_per_user', 3, 1, 10);
  v_max_hour int := public.djomy_config_int('event_payment_max_orders_per_hour', 10, 1, 50);
begin
  if coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'boost_payments_enabled'), false) is not true
     or coalesce((select (value #>> '{}')::boolean from public.app_config where key = 'boost_offer_enabled'), false) is not true then
    raise exception 'BOOST_PAYMENT_NOT_CONFIGURED';
  end if;
  -- Un Boost n'a de sens que pour un profil visible dans Découvrir.
  if p_user is null or not public.is_discoverable(p_user) then raise exception 'PROFILE_NOT_READY'; end if;
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::bigint end into v_price
    from public.app_config where key = 'boost_offer_price_gnf';
  if v_price is null or v_price <= 0 then raise exception 'BOOST_NOT_AVAILABLE'; end if;

  perform pg_advisory_xact_lock(hashtextextended('djomy_premium:' || p_user::text, 0));
  perform public.djomy_expire_stale_premium_orders(p_user);
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'boost' and provider = 'djomy_sandbox'
         and created_at > now() - interval '1 hour') >= v_max_hour then
    raise exception 'EVENT_PAYMENT_RATE_LIMITED';
  end if;
  if (select count(*) from public.transactions
       where user_id = p_user and service = 'boost' and provider = 'djomy_sandbox' and status = 'pending') >= v_max_pending then
    raise exception 'EVENT_PAYMENT_TOO_MANY_PENDING';
  end if;

  v_reference := 'ZB-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16));
  insert into public.transactions(reference, user_id, service, order_ref, amount, currency, method, provider, status,
                                  idempotency_key)
  values (v_reference, p_user, 'boost', 'boost:' || v_minutes, v_price, 'GNF', 'djomy_gateway', 'djomy_sandbox', 'pending',
          gen_random_uuid()::text)
  returning id into v_tx;
  insert into public.transaction_events(transaction_id, old_status, new_status, source, actor)
    values (v_tx, null, 'pending', 'djomy_sandbox', p_user);

  return jsonb_build_object(
    'reference', v_reference,
    'duration_minutes', v_minutes,
    'total_gnf', v_price,
    'currency', 'GNF',
    'expires_at', now() + make_interval(mins => public.djomy_config_int('event_payment_pending_minutes', 30, 5, 240))
  );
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
   where reference = p_reference and service in ('premium', 'boost') and provider = 'djomy_sandbox' for update;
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
   where reference = p_reference and user_id = p_user and service in ('premium', 'boost') and provider = 'djomy_sandbox';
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
begin
  if p_source not in ('webhook', 'member_check') then raise exception 'INVALID_PAYMENT_SOURCE'; end if;
  if p_source = 'webhook' and (p_event_id is null or v_type not like 'payment.%') then raise exception 'INVALID_DJOMY_WEBHOOK'; end if;

  if p_reference is not null and p_reference ~ '^Z[PB]-[0-9A-F]{16}$' then
    select id into v_tx_id from public.transactions where reference = p_reference and service in ('premium', 'boost');
  end if;
  if v_tx_id is null and p_transaction_id is not null then
    select id into v_tx_id from public.transactions
     where provider = 'djomy_sandbox' and provider_ref = p_transaction_id and service in ('premium', 'boost');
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
    elsif v_next = 'confirmed' and v_tx.service = 'boost' then
      -- Durée figée sur la commande ; un Boost en cours est prolongé à partir de sa fin.
      v_minutes := greatest(10, least(1440, coalesce(nullif(split_part(v_tx.order_ref, ':', 2), '')::int, 60)));
      v_start := greatest(now(), coalesce((select max(b.ends_at) from public.profile_boosts b
                                            where b.user_id = v_tx.user_id and b.status = 'active' and b.ends_at > now()), now()));
      insert into public.profile_boosts(user_id, transaction_id, starts_at, ends_at)
      values (v_tx.user_id, v_tx.id, v_start, v_start + make_interval(mins => v_minutes));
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
    end if;
  end if;

  return jsonb_build_object('accepted', v_accepted, 'reason', v_reason, 'reference', v_tx.reference,
    'status', case when v_next is not null then
                case v_next when 'confirmed' then 'paid' else v_next::text end
              else public.djomy_premium_client_status(v_tx) end);
end;
$$;

create or replace function public.my_premium_payment_status(p_reference text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_tx public.transactions;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_tx from public.transactions
   where reference = p_reference and user_id = auth.uid() and service in ('premium', 'boost');
  if not found then raise exception 'PREMIUM_ORDER_NOT_FOUND'; end if;
  return jsonb_build_object('reference', v_tx.reference, 'plan_code', v_tx.order_ref,
    'status', public.djomy_premium_client_status(v_tx));
end;
$$;

-- ───────────── Effet du Boost : seul l'ordre change (profils boostés d'abord), toutes les conditions sont reprises
-- à l'identique de 0052 (discovery_feed) et 0091 (discovery_feed_nearby).

create or replace function discovery_feed(p_limit int default 20)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text,
  marriage_horizon marriage_horizon, profession text, languages text[], interests text[],
  is_verified boolean, is_premium boolean, photo_path text
)
language sql stable security definer set search_path = public as $$
  with me as (
    select p.*, s.confession as my_confession, age_of(p.birth_date) as my_age, is_premium(p.id) as my_premium
    from profiles p left join profile_sensitive s on s.user_id = p.id
    where p.id = auth.uid() and p.status = 'active' and p.account_type = 'candidate'
  )
  select c.id, c.display_name, age_of(c.birth_date), ci.name, c.country_code, c.bio,
         c.marriage_horizon, coalesce(pr.label_fr, c.profession_other), c.languages, c.interests,
         true, is_premium(c.id),
         (select ph.storage_path from profile_photos ph
           where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
           order by ph.position limit 1)
  from me
  join profiles c on c.id <> me.id
  left join discovery_preferences mp on mp.user_id = me.id
  left join discovery_preferences cp on cp.user_id = c.id
  left join profile_sensitive cs on cs.user_id = c.id
  left join cities ci on ci.id = c.city_id
  left join professions pr on pr.id = c.profession_id
  where is_discoverable(c.id)
    -- Filtres réciproques (§31.2) : genre recherché, âge, pays, confession
    and c.gender = me.seeking_gender and c.seeking_gender = me.gender
    and age_of(c.birth_date) between coalesce(mp.age_min, 18) and coalesce(mp.age_max, 99)
    and me.my_age between coalesce(cp.age_min, 18) and coalesce(cp.age_max, 99)
    and c.country_code = any (coalesce(mp.country_codes, array[me.country_code]))
    and me.country_code = any (coalesce(cp.country_codes, array[c.country_code]))
    and confession_ok(mp.confession_mode, mp.confessions, me.my_confession, cs.confession)
    and confession_ok(cp.confession_mode, cp.confessions, cs.confession, me.my_confession)
    -- Ville ou commune choisie par le membre (sens unique ; liste vide = toutes)
    and (coalesce(cardinality(mp.city_ids), 0) = 0 or c.city_id = any (mp.city_ids))
    -- Filtres avancés (sens unique ; liste vide = tous) : seulement pour un membre Premium.
    -- Une information non renseignée ne correspond à aucun choix.
    and (not me.my_premium or (
          (coalesce(cardinality(mp.languages), 0) = 0 or c.languages && mp.languages)
      and (coalesce(cardinality(mp.marriage_horizons), 0) = 0 or c.marriage_horizon = any (mp.marriage_horizons))
      and (coalesce(cardinality(mp.marital_statuses), 0) = 0 or c.marital_status = any (mp.marital_statuses))
      and (coalesce(cardinality(mp.education_keys), 0) = 0 or c.education_key = any (mp.education_keys))
      and (mp.children_max is null or c.children_count <= mp.children_max)
    ))
    -- Sécurité et historique
    and not blocked_between(me.id, c.id)
    and not exists (select 1 from interests i where i.from_user = me.id and i.to_user = c.id)
    and not exists (select 1 from passes x where x.from_user = me.id and x.to_user = c.id)
    and not exists (select 1 from matches m where m.user_a = least(me.id, c.id) and m.user_b = greatest(me.id, c.id))
    -- Incognito : visible uniquement par les personnes déjà aimées
    and (not c.incognito or exists (select 1 from interests i where i.from_user = c.id and i.to_user = me.id))
  order by is_boosted(c.id) desc, c.last_active_at desc
  limit least(greatest(p_limit, 1), 50);
$$;

create or replace function public.discovery_feed_nearby(p_limit int default 50)
returns table (
  id uuid, display_name text, age int, city text, country_code text, bio text,
  marriage_horizon public.marriage_horizon, profession text, languages text[], interests text[],
  is_verified boolean, is_premium boolean, photo_path text
)
language sql stable security definer set search_path = public as $$
  with me as (
    select p.*, s.confession as my_confession, public.age_of(p.birth_date) as my_age,
           public.is_premium(p.id) as my_premium
    from public.profiles p
    left join public.profile_sensitive s on s.user_id = p.id
    where p.id = auth.uid() and p.status = 'active' and p.account_type = 'candidate'
  )
  select c.id, c.display_name, public.age_of(c.birth_date), ci.name, c.country_code, c.bio,
         c.marriage_horizon, coalesce(pr.label_fr, c.profession_other), c.languages, c.interests,
         c.verification_status = 'approved', public.is_premium(c.id),
         (select ph.storage_path from public.profile_photos ph
          where ph.user_id = c.id and ph.moderation = 'approved' and ph.visibility = 'public'
          order by ph.position limit 1)
  from me
  join public.profiles c on c.id <> me.id and c.city_id = me.city_id
  left join public.discovery_preferences mp on mp.user_id = me.id
  left join public.discovery_preferences cp on cp.user_id = c.id
  left join public.profile_sensitive cs on cs.user_id = c.id
  left join public.cities ci on ci.id = c.city_id
  left join public.professions pr on pr.id = c.profession_id
  where public.is_discoverable(c.id)
    and c.gender = me.seeking_gender and c.seeking_gender = me.gender
    and public.age_of(c.birth_date) between coalesce(mp.age_min, 18) and coalesce(mp.age_max, 99)
    and me.my_age between coalesce(cp.age_min, 18) and coalesce(cp.age_max, 99)
    and c.country_code = any (coalesce(mp.country_codes, array[me.country_code]))
    and me.country_code = any (coalesce(cp.country_codes, array[c.country_code]))
    and public.confession_ok(mp.confession_mode, mp.confessions, me.my_confession, cs.confession)
    and public.confession_ok(cp.confession_mode, cp.confessions, cs.confession, me.my_confession)
    and (not me.my_premium or (
          (coalesce(cardinality(mp.languages), 0) = 0 or c.languages && mp.languages)
      and (coalesce(cardinality(mp.marriage_horizons), 0) = 0 or c.marriage_horizon = any (mp.marriage_horizons))
      and (coalesce(cardinality(mp.marital_statuses), 0) = 0 or c.marital_status = any (mp.marital_statuses))
      and (coalesce(cardinality(mp.education_keys), 0) = 0 or c.education_key = any (mp.education_keys))
      and (mp.children_max is null or c.children_count <= mp.children_max)
    ))
    and not public.blocked_between(me.id, c.id)
    and not exists (select 1 from public.interests i where i.from_user = me.id and i.to_user = c.id)
    and not exists (select 1 from public.passes x where x.from_user = me.id and x.to_user = c.id)
    and not exists (
      select 1 from public.matches m
      where m.user_a = least(me.id, c.id) and m.user_b = greatest(me.id, c.id)
    )
    and (not c.incognito or exists (
      select 1 from public.interests i where i.from_user = c.id and i.to_user = me.id
    ))
  order by public.is_boosted(c.id) desc, c.last_active_at desc
  limit greatest(1, least(coalesce(p_limit, 50), 50));
$$;

revoke execute on function public.is_boosted(uuid), public.djomy_create_boost_order(uuid) from public, anon, authenticated;
grant execute on function public.djomy_create_boost_order(uuid) to service_role;
revoke execute on function public.my_boost_status() from public, anon;
grant execute on function public.my_boost_status() to authenticated;
$m0122$;
    raise notice '0122_djomy_boost_sandbox : appliquée';
  end if;
end $zaya$;

commit;
