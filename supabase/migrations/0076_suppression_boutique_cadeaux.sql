-- Retrait complet de la Boutique de cadeaux sur demande du propriétaire (28/11/2026).
-- Les achats, envois et débits passés restent lisibles : l'historique financier est append-only.
-- La Fleur Premium de la migration 0073 reste un compliment distinct, hors Boutique.

insert into public.app_config (key, value, description, is_public) values
  ('shop_enabled', 'false', 'Boutique de cadeaux désactivée à la demande du propriétaire', true),
  ('shop_compliments_enabled', 'false', 'Compliments de Boutique désactivés', true)
on conflict (key) do update
set value = excluded.value, description = excluded.description, is_public = excluded.is_public;

update public.shop_items
set active = false, updated_at = now()
where active;

create or replace function public.shop_catalog() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'enabled', false,
    'coins', coalesce((select sum(amount) from wallet_transactions
                       where user_id = auth.uid() and category = 'coins'), 0),
    'payments_open', false,
    'items', '[]'::jsonb)
  where auth.uid() is not null;
$$;

create or replace function public.send_shop_item(p_item uuid, p_to uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  raise exception 'FEATURE_DISABLED';
end;
$$;

create or replace function public.admin_save_shop_item(p_id uuid, p_item jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if not auth_is_staff(array['super_admin', 'admin', 'finance']::staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  raise exception 'FEATURE_DISABLED';
  return null;
end;
$$;
