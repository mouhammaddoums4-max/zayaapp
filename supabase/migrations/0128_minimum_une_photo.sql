insert into public.app_config (key, value, description, is_public)
values (
  'min_profile_photos',
  '1'::jsonb,
  'Nombre minimum de photos pour demander la vérification du profil',
  true
)
on conflict (key) do update set
  value = excluded.value,
  description = excluded.description,
  is_public = excluded.is_public;
