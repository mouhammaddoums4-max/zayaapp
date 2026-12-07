-- ZAYA — MISE À JOUR : migration 0140 (unicité des e-mails de contact et garde-fou de l’inscription).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.profiles') is null or to_regclass('public.profile_contact_details') is null then raise exception 'Les migrations 0001 (profils) et 0129 (e-mail de contact privé) doivent d''abord etre appliquees.'; end if;
end $zaya$;

-- ═════════════════════════════ 0140_signup_unique_phone_email.sql
do $zaya$
begin
  if undefined then
    raise notice '0140_signup_unique_phone_email : déjà présente, ignorée';
  else
    execute $m0140$
-- Une identité de contact ne peut appartenir qu'à un seul compte.
-- N'expose aucune adresse : l'API renvoie uniquement un code de disponibilité.
do $migration$
begin
  if exists (
    select 1
    from public.profile_contact_details
    group by lower(btrim(email))
    having count(*) > 1
  ) then
    raise exception 'DUPLICATE_CONTACT_EMAILS_EXIST';
  end if;
end;
$migration$;

create unique index if not exists profile_contact_details_email_unique
  on public.profile_contact_details (lower(btrim(email)));

create or replace function public.assert_signup_profile_available() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_status public.profile_status;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select status into v_status from public.profiles where id = auth.uid();
  if v_status is not null and v_status <> 'draft' then raise exception 'PHONE_ALREADY_REGISTERED'; end if;
end;
$$;

create or replace function public.set_my_contact_email(p_email text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid();
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  if v_user is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if v_email = '' then
    delete from public.profile_contact_details where user_id = v_user;
    return;
  end if;
  if char_length(v_email) > 254 or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' then
    raise exception 'INVALID_CONTACT_EMAIL';
  end if;
  if exists (select 1 from public.profile_contact_details where lower(btrim(email)) = v_email and user_id <> v_user) then
    raise exception 'EMAIL_ALREADY_REGISTERED';
  end if;
  begin
    insert into public.profile_contact_details(user_id, email) values (v_user, v_email)
    on conflict (user_id) do update set email = excluded.email;
  exception when unique_violation then
    raise exception 'EMAIL_ALREADY_REGISTERED';
  end;
end;
$$;

revoke all on function public.assert_signup_profile_available(), public.set_my_contact_email(text) from public, anon;
grant execute on function public.assert_signup_profile_available(), public.set_my_contact_email(text) to authenticated;

-- Toute modification passe par la fonction qui garantit l'unicité de l'e-mail.
revoke insert, update, delete on public.profile_contact_details from authenticated;
grant select on public.profile_contact_details to authenticated;
$m0140$;
    raise notice '0140_signup_unique_phone_email : appliquée';
  end if;
end $zaya$;

commit;
