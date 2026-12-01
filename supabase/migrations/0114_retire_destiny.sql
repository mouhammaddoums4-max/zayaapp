-- Retire l'assistant Destiny et son RPC côté serveur ; Zaya+ reste un onglet produit distinct.
insert into public.app_config (key, value, description, is_public)
values
  ('destiny_enabled', 'false'::jsonb, 'Fonction Destiny retirée de l’application', true),
  ('magic_enabled', 'false'::jsonb, 'Ancienne boule Destiny désactivée', true)
on conflict (key) do update set value = excluded.value, description = excluded.description, is_public = excluded.is_public;

revoke execute on function public.destiny_recommendations(jsonb, integer) from public, anon, authenticated;
