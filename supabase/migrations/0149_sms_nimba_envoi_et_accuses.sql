-- 0149 : envoi réel des codes SMS par Nimba et accusés de livraison (demande du propriétaire du 03/12/2026).
-- Réconciliation Git : ces objets ont été appliqués en ligne le 03/12/2026 (ancienne numérotation 0132) mais
-- n'étaient pas dans le dépôt. Cette migration est IDEMPOTENTE : sûre qu'elle ait déjà été appliquée ou non.
--
-- 1. Plafond mensuel en NOMBRE de SMS (`sms_monthly_max_count`). Le coût unitaire Nimba n'est pas confirmé
--    (décision B3) : le plafond en GNF (`sms_monthly_budget_gnf`) reste disponible et s'applique en plus s'il est
--    supérieur à 0. Valeur : 100 SMS/mois (crédit prépayé présent sur le compte Nimba). Sans aucun plafond, rien ne part.
-- 2. La décision d'envoyer est prise par la base (`sms_send_check`), appelée par la fonction Edge send-sms-hook avec
--    la clé de service : plafond du mois, puis limite par numéro (3 codes par 15 minutes, réglable).
-- 3. Accusés de livraison : la fonction Edge nimba-webhook reçoit les notifications de Nimba. Chaque notification est
--    gardée telle quelle (append-only), numéros remplacés par leur empreinte ; l'état est reporté sur la ligne sms_log.

insert into public.app_config (key, value, description, is_public) values
  ('sms_monthly_max_count', '100'::jsonb,
   'Nombre maximum de SMS envoyés par mois (0 = pas de plafond en nombre ; décision B3)', false),
  ('sms_max_per_phone_15min', '3'::jsonb,
   'Nombre maximum de codes SMS envoyés au même numéro par tranche de 15 minutes', false)
on conflict (key) do nothing;

alter table public.sms_log add column if not exists delivery_status text;
alter table public.sms_log add column if not exists delivery_updated_at timestamptz;

create index if not exists sms_log_provider_ref_idx on public.sms_log (provider_ref) where provider_ref is not null;
create index if not exists sms_log_phone_recent_idx on public.sms_log (phone_hash, created_at);

create table if not exists public.sms_delivery_events (
  id bigint generated always as identity primary key,
  provider_ref text,
  status text,
  payload jsonb not null,
  received_at timestamptz not null default now()
);
create index if not exists sms_delivery_events_ref_idx on public.sms_delivery_events (provider_ref);

drop trigger if exists sms_delivery_events_append_only on public.sms_delivery_events;
create trigger sms_delivery_events_append_only before update or delete on public.sms_delivery_events
  for each row execute function public.forbid_change();

alter table public.sms_delivery_events enable row level security;
revoke all on public.sms_delivery_events from public, anon, authenticated;
grant select on public.sms_delivery_events to authenticated;
drop policy if exists sms_delivery_events_select on public.sms_delivery_events;
create policy sms_delivery_events_select on public.sms_delivery_events for select to authenticated
  using (public.auth_is_staff(array['super_admin', 'finance', 'tech']::public.staff_role[]));

-- Décide si un code peut partir vers ce numéro (empreinte SHA-256 du numéro, jamais le numéro en clair).
-- Renvoie 'ok', 'blocked_budget' ou 'rate_limited' ; un refus est consigné dans sms_log.
create or replace function public.sms_send_check(p_phone_hash text) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_max int := public.cfg_int('sms_monthly_max_count', 0);
  v_budget numeric := coalesce((select (value #>> '{}')::numeric from public.app_config
                                 where key = 'sms_monthly_budget_gnf'), 0);
  v_unit numeric := coalesce((select (value #>> '{}')::numeric from public.app_config
                               where key = 'sms_unit_cost_gnf'), 0);
  v_month timestamptz := date_trunc('month', now() at time zone 'utc') at time zone 'utc';
  v_sent int;
  v_spent numeric;
begin
  if coalesce(length(p_phone_hash), 0) < 16 then raise exception 'INVALID_PHONE_HASH'; end if;

  select count(*), coalesce(sum(cost_gnf), 0) into v_sent, v_spent
    from public.sms_log where status = 'sent' and created_at >= v_month;
  if (v_max <= 0 and v_budget <= 0)
     or (v_max > 0 and v_sent >= v_max)
     or (v_budget > 0 and v_spent + v_unit > v_budget) then
    insert into public.sms_log (phone_hash, status) values (p_phone_hash, 'blocked_budget');
    return 'blocked_budget';
  end if;

  if (select count(*) from public.sms_log
       where phone_hash = p_phone_hash and created_at > now() - interval '15 minutes'
         and status not in ('blocked_rate', 'blocked_budget'))
     >= public.cfg_int('sms_max_per_phone_15min', 3) then
    insert into public.sms_log (phone_hash, status) values (p_phone_hash, 'blocked_rate');
    return 'rate_limited';
  end if;
  return 'ok';
end;
$$;

-- Résultat d'un envoi à Nimba (appelée par send-sms-hook après l'appel à l'API).
create or replace function public.sms_send_result(p_phone_hash text, p_ok boolean, p_http_status int, p_provider_ref text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.sms_log (phone_hash, status, cost_gnf, provider_ref)
  values (
    p_phone_hash,
    case when p_ok then 'sent' else 'error_' || coalesce(p_http_status, 0) end,
    case when p_ok then coalesce((select (value #>> '{}')::numeric from public.app_config
                                   where key = 'sms_unit_cost_gnf'), 0) else 0 end,
    nullif(btrim(coalesce(p_provider_ref, '')), '')
  );
end;
$$;

-- Accusé de livraison Nimba (appelée par nimba-webhook). Le contenu est gardé tel quel ; l'état est reporté sur le
-- SMS correspondant quand l'identifiant du message est connu. Renvoie le nombre de lignes sms_log mises à jour.
create or replace function public.sms_record_delivery(p_provider_ref text, p_status text, p_payload jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_ref text := nullif(btrim(coalesce(p_provider_ref, '')), '');
  v_status text := nullif(lower(btrim(coalesce(p_status, ''))), '');
  v_n int := 0;
begin
  insert into public.sms_delivery_events (provider_ref, status, payload)
  values (v_ref, v_status, coalesce(p_payload, '{}'::jsonb));
  if v_ref is not null and v_status is not null then
    update public.sms_log
       set delivery_status = left(v_status, 40), delivery_updated_at = now()
     where provider_ref = v_ref;
    get diagnostics v_n = row_count;
  end if;
  return v_n;
end;
$$;

revoke execute on function public.sms_send_check(text), public.sms_send_result(text, boolean, int, text),
  public.sms_record_delivery(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.sms_send_check(text), public.sms_send_result(text, boolean, int, text),
  public.sms_record_delivery(text, text, jsonb) to service_role;
