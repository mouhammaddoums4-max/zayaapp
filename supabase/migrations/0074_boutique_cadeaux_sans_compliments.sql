-- Retirer les compliments du catalogue de la Boutique à la demande du propriétaire.
-- Les envois et débits déjà réalisés restent dans l'historique financier ; aucune ligne n'est effacée.
insert into public.app_config (key, value, description, is_public) values
  ('shop_compliments_enabled', 'false', 'Afficher et autoriser les compliments de la Boutique', true)
on conflict (key) do update set value = 'false', description = excluded.description, is_public = true;

create or replace function public.shop_catalog() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'enabled', cfg_bool('shop_enabled', false),
    'coins', coalesce((select sum(amount) from wallet_transactions
                       where user_id = auth.uid() and category = 'coins'), 0),
    'payments_open', cfg_bool('payments_enabled', false),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'code', i.code, 'kind', i.kind, 'name_fr', i.name_fr, 'name_en', i.name_en, 'emoji', i.emoji,
        'image_path', i.image_path, 'message_fr', i.message_fr, 'message_en', i.message_en,
        'price_coins', i.price_coins, 'rarity', i.rarity) order by i.position, i.name_fr)
      from shop_items i where i.active and (i.kind <> 'compliment' or cfg_bool('shop_compliments_enabled', false))),
      '[]'::jsonb))
  where auth.uid() is not null;
$$;

create or replace function public.send_shop_item(p_item uuid, p_to uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_item shop_items;
  v_balance int;
  v_send uuid;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not cfg_bool('shop_enabled', false) then raise exception 'FEATURE_DISABLED'; end if;
  select * into v_item from shop_items where id = p_item and active;
  if not found or (v_item.kind = 'compliment' and not cfg_bool('shop_compliments_enabled', false)) then
    raise exception 'ITEM_NOT_FOUND';
  end if;
  if v_item.price_coins is null then raise exception 'PRICE_NOT_SET'; end if;
  if p_to is null or p_to = v_me then raise exception 'INVALID_TARGET'; end if;
  if not exists (select 1 from profiles where id = p_to and status = 'active') or blocked_between(v_me, p_to) then
    raise exception 'TARGET_UNAVAILABLE';
  end if;
  if (select count(*) from shop_sends where from_user = v_me and created_at >= now() - interval '24 hours')
     >= cfg_int('shop_sends_per_day', 20) then
    raise exception 'DAILY_LIMIT';
  end if;

  perform pg_advisory_xact_lock(hashtext('wallet:' || v_me::text));
  select coalesce(sum(amount), 0) into v_balance from wallet_transactions where user_id = v_me and category = 'coins';
  if v_balance < v_item.price_coins then raise exception 'INSUFFICIENT_COINS'; end if;

  insert into shop_sends (item_id, from_user, to_user, price_coins)
    values (v_item.id, v_me, p_to, v_item.price_coins) returning id into v_send;
  insert into wallet_transactions (user_id, category, asset, amount, reason, ref)
    values (v_me, 'coins', 'coins', -v_item.price_coins,
            'Cadeau envoyé : ' || v_item.name_fr, 'shop:' || v_send);
  return jsonb_build_object('status', 'sent', 'send_id', v_send, 'coins', v_balance - v_item.price_coins);
end;
$$;
