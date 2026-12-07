-- ZAYA — MISE À JOUR : migrations 0128-0129 (minimum d’une photo pour la verification, e-mail de contact prive).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.app_config') is null then raise exception 'La base ZAYA doit etre installee avant cette mise a jour.'; end if;
  if to_regprocedure('public.export_my_data()') is null then raise exception 'La migration 0008 (export des donnees) doit etre appliquee avant cette mise a jour.'; end if;
end $zaya$;

-- ═════════════════════════════ 0128_minimum_une_photo.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'min_profile_photos' and value = '1'::jsonb) then
    raise notice '0128_minimum_une_photo : déjà présente, ignorée';
  else
    execute $m0128$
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
$m0128$;
    raise notice '0128_minimum_une_photo : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0129_email_contact_prive.sql
do $zaya$
begin
  if to_regclass('public.profile_contact_details') is not null and to_regprocedure('public.export_my_data_without_contact()') is not null then
    raise notice '0129_email_contact_prive : déjà présente, ignorée';
  else
    execute $m0129$
create table public.profile_contact_details (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  email text not null,
  created_at timestamptz not null default now(),
  constraint profile_contact_details_email_check check (
    char_length(email) between 3 and 254
    and email = lower(btrim(email))
    and email ~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
  )
);

alter table public.profile_contact_details enable row level security;

create policy profile_contact_details_own on public.profile_contact_details
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

revoke all on public.profile_contact_details from public, anon;
grant select, insert, update, delete on public.profile_contact_details to authenticated;

alter function public.export_my_data() rename to export_my_data_without_contact;

create function public.export_my_data() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  return public.export_my_data_without_contact() || jsonb_build_object(
    'contact_email', (select email from public.profile_contact_details where user_id = auth.uid())
  );
end;
$$;

revoke execute on function public.export_my_data_without_contact() from public, anon, authenticated;
revoke execute on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
$m0129$;
    raise notice '0129_email_contact_prive : appliquée';
  end if;
end $zaya$;

commit;
