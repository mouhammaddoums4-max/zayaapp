-- ZAYA — MISE À JOUR : migration 0082 (evenements publies, reservation, affiches et codes promo).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.staff_roles') is null then raise exception 'Le schema de base de ZAYA doit d''abord etre applique.'; end if;
end $zaya$;

-- ═════════════════════════════ 0082_evenements_admin.sql
do $zaya$
begin
  if to_regclass('public.zaya_events') is not null then
    raise notice '0082_evenements_admin : déjà présente, ignorée';
  else
    execute $m0082$
-- Événements administrés, réservations gratuites et devis de billets avec code promotionnel.
-- L'achat payant reste fermé jusqu'à la validation d'un prestataire marchand et de son circuit de paiement (décision C8).

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('event-posters', 'event-posters', true, 10485760, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set
  public = true,
  file_size_limit = 10485760,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

create policy event_posters_staff_upload on storage.objects for insert to authenticated
  with check (
    bucket_id = 'event-posters'
    and (storage.foldername(name))[1] = auth.uid()::text
    and public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[])
  );

create table public.zaya_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 3 and 100),
  category text not null default 'concert' check (category in ('concert', 'rencontre', 'communaute', 'sortie', 'autre')),
  description text not null check (char_length(description) between 1 and 3000),
  city text not null check (char_length(city) between 2 and 100),
  country_code text not null references public.countries(code),
  starts_at timestamptz not null,
  poster_url text check (poster_url is null or poster_url ~ '^https://[^[:space:]]+$'),
  ticket_price_gnf bigint not null default 0 check (ticket_price_gnf >= 0),
  capacity int not null check (capacity between 1 and 1000000),
  reserved_count int not null default 0 check (reserved_count between 0 and capacity),
  promo_code text,
  promo_percent int,
  promo_limit int check (promo_limit is null or promo_limit > 0),
  status text not null default 'draft' check (status in ('draft', 'published', 'cancelled')),
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((promo_code is null and promo_percent is null) or
         (promo_code is not null and char_length(promo_code) between 3 and 32 and promo_percent between 1 and 100))
);
create index zaya_events_public_idx on public.zaya_events (starts_at) where status = 'published';
alter table public.zaya_events enable row level security;
revoke all on public.zaya_events from public, anon, authenticated;

-- Les commandes financières ne sont jamais écrasées. Les changements de statut sont des événements append-only.
create table public.event_orders (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique,
  idempotency_key uuid not null unique,
  user_id uuid not null references public.profiles(id),
  event_id uuid not null references public.zaya_events(id),
  quantity int not null check (quantity between 1 and 8),
  unit_price_gnf bigint not null check (unit_price_gnf >= 0),
  subtotal_gnf bigint not null check (subtotal_gnf >= 0),
  discount_gnf bigint not null default 0 check (discount_gnf between 0 and subtotal_gnf),
  total_gnf bigint not null check (total_gnf = subtotal_gnf - discount_gnf),
  promo_code text,
  currency text not null default 'GNF',
  created_at timestamptz not null default now()
);
create index event_orders_user_idx on public.event_orders (user_id, created_at desc);
alter table public.event_orders enable row level security;
revoke all on public.event_orders from public, anon, authenticated;
create trigger event_orders_append_only before update or delete on public.event_orders
  for each row execute function public.forbid_change();

create table public.event_order_events (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.event_orders(id),
  status text not null check (status in ('reserved', 'pending_payment', 'paid', 'failed', 'cancelled', 'refunded')),
  source text not null,
  actor uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.event_order_events enable row level security;
revoke all on public.event_order_events from public, anon, authenticated;
create trigger event_order_events_append_only before update or delete on public.event_order_events
  for each row execute function public.forbid_change();

create table public.event_promo_redemptions (
  id bigint generated always as identity primary key,
  event_id uuid not null references public.zaya_events(id),
  order_id uuid not null unique references public.event_orders(id),
  user_id uuid not null references public.profiles(id),
  code text not null,
  discount_gnf bigint not null check (discount_gnf > 0),
  created_at timestamptz not null default now(),
  unique (event_id, user_id)
);
alter table public.event_promo_redemptions enable row level security;
revoke all on public.event_promo_redemptions from public, anon, authenticated;
create trigger event_promo_redemptions_append_only before update or delete on public.event_promo_redemptions
  for each row execute function public.forbid_change();

create function public.can_manage_events() returns boolean
language sql stable security definer set search_path = public as $$
  select public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]);
$$;

create function public.events_feed(p_limit int default 50)
returns table (
  event_id uuid,
  title text,
  category text,
  description text,
  city text,
  country_code text,
  country_name text,
  starts_at timestamptz,
  poster_url text,
  ticket_price_gnf bigint,
  capacity int,
  remaining_seats int
)
language sql stable security definer set search_path = public as $$
  select e.id, e.title, e.category, e.description, e.city, e.country_code, c.name_fr, e.starts_at, e.poster_url,
         e.ticket_price_gnf, e.capacity, greatest(0, e.capacity - e.reserved_count)
  from public.zaya_events e
  join public.countries c on c.code = e.country_code
  where e.status = 'published' and e.starts_at >= now()
  order by e.starts_at
  limit least(greatest(coalesce(p_limit, 50), 1), 100);
$$;

create function public.admin_save_event(p_id uuid, p_data jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_id uuid;
  v_title text := nullif(btrim(p_data ->> 'title'), '');
  v_category text := coalesce(nullif(btrim(p_data ->> 'category'), ''), 'concert');
  v_description text := nullif(btrim(p_data ->> 'description'), '');
  v_city text := nullif(btrim(p_data ->> 'city'), '');
  v_country text := upper(nullif(btrim(p_data ->> 'country_code'), ''));
  v_starts_at timestamptz;
  v_poster text := nullif(btrim(p_data ->> 'poster_url'), '');
  v_price bigint := coalesce(nullif(p_data ->> 'ticket_price_gnf', '')::bigint, 0);
  v_capacity int := coalesce(nullif(p_data ->> 'capacity', '')::int, 0);
  v_promo text := nullif(upper(btrim(p_data ->> 'promo_code')), '');
  v_percent int := nullif(p_data ->> 'promo_percent', '')::int;
  v_promo_limit int := nullif(p_data ->> 'promo_limit', '')::int;
  v_old jsonb;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then raise exception 'FORBIDDEN'; end if;
  if v_title is null or char_length(v_title) not between 3 and 100
     or v_category not in ('concert', 'rencontre', 'communaute', 'sortie', 'autre')
     or v_description is null or char_length(v_description) not between 1 and 3000
     or v_city is null or char_length(v_city) not between 2 and 100
     or not exists (select 1 from public.countries c where c.code = v_country)
     or v_price < 0 or v_capacity not between 1 and 1000000
     or (v_promo is null and v_percent is not null)
     or (v_promo is not null and (char_length(v_promo) not between 3 and 32 or v_percent is null
                                  or v_percent not between 1 and 100))
     or (v_promo_limit is not null and v_promo_limit < 1) then
    raise exception 'INVALID_EVENT';
  end if;
  begin
    v_starts_at := (p_data ->> 'starts_at')::timestamptz;
  exception when others then
    raise exception 'INVALID_EVENT_DATE';
  end;
  if v_starts_at <= now() then raise exception 'INVALID_EVENT_DATE'; end if;
  if v_poster is not null and (length(v_poster) > 2048 or v_poster !~ '^https://[^[:space:]]+$') then
    raise exception 'INVALID_EVENT_POSTER';
  end if;

  if p_id is null then
    insert into public.zaya_events(title, category, description, city, country_code, starts_at, poster_url, ticket_price_gnf,
                                   capacity, promo_code, promo_percent, promo_limit, status, created_by, updated_by)
    values (v_title, v_category, v_description, v_city, v_country, v_starts_at, v_poster, v_price,
            v_capacity, v_promo, v_percent, v_promo_limit, 'published', v_me, v_me)
    returning id into v_id;
  else
    select to_jsonb(e) into v_old from public.zaya_events e where e.id = p_id for update;
    if v_old is null then raise exception 'EVENT_NOT_FOUND'; end if;
    if v_capacity < coalesce((v_old ->> 'reserved_count')::int, 0) then raise exception 'EVENT_CAPACITY_BELOW_RESERVED'; end if;
    update public.zaya_events
       set title = v_title, category = v_category, description = v_description, city = v_city, country_code = v_country,
           starts_at = v_starts_at, poster_url = v_poster, ticket_price_gnf = v_price, capacity = v_capacity,
           promo_code = v_promo, promo_percent = v_percent, promo_limit = v_promo_limit,
           status = 'published', updated_by = v_me, updated_at = now()
     where id = p_id returning id into v_id;
  end if;
  perform public.write_audit('event_publish', 'zaya_event', v_id::text, v_old,
    jsonb_build_object('title', v_title, 'category', v_category, 'city', v_city, 'country_code', v_country, 'starts_at', v_starts_at,
                       'ticket_price_gnf', v_price, 'capacity', v_capacity, 'promo_code', v_promo,
                       'promo_percent', v_percent, 'status', 'published'), null);
  return v_id;
end;
$$;

create function public.admin_cancel_event(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_old jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then raise exception 'FORBIDDEN'; end if;
  select to_jsonb(e) into v_old from public.zaya_events e where e.id = p_id for update;
  if v_old is null then raise exception 'EVENT_NOT_FOUND'; end if;
  update public.zaya_events set status = 'cancelled', updated_by = auth.uid(), updated_at = now() where id = p_id;
  perform public.write_audit('event_cancel', 'zaya_event', p_id::text, v_old,
                             jsonb_build_object('status', 'cancelled'), null);
end;
$$;

create function public.my_event_quote(p_event uuid, p_quantity int, p_promo_code text default null) returns jsonb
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

create function public.my_event_reserve_free(p_event uuid, p_quantity int, p_promo_code text default null) returns jsonb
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
  insert into public.event_order_events(order_id, status, source, actor) values (v_order, 'reserved', 'free_reservation', v_me);
  if v_promo_valid and v_discount > 0 then
    insert into public.event_promo_redemptions(event_id, order_id, user_id, code, discount_gnf)
    values (p_event, v_order, v_me, upper(btrim(p_promo_code)), v_discount);
  end if;
  return jsonb_build_object('reference', v_reference, 'quantity', p_quantity);
end;
$$;

revoke execute on function public.can_manage_events(), public.events_feed(int), public.admin_save_event(uuid, jsonb),
  public.admin_cancel_event(uuid), public.my_event_quote(uuid, int, text), public.my_event_reserve_free(uuid, int, text)
  from public, anon;
grant execute on function public.can_manage_events(), public.events_feed(int), public.admin_save_event(uuid, jsonb),
  public.admin_cancel_event(uuid), public.my_event_quote(uuid, int, text), public.my_event_reserve_free(uuid, int, text)
  to authenticated;
$m0082$;
    raise notice '0082_evenements_admin : appliquée';
  end if;
end $zaya$;

commit;
