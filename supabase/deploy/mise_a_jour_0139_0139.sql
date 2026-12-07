-- ZAYA — MISE À JOUR : migration 0139 (accès gratuit à la découverte après inscription).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.profiles') is null or to_regclass('public.discovery_preferences') is null then raise exception 'La base ZAYA doit etre installee avant cette mise a jour.'; end if;
  if to_regprocedure('public.complete_onboarding()') is null then raise exception 'La migration 0002 (inscription) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0139_signup_free_browse.sql
do $zaya$
begin
  if undefined then
    raise notice '0139_signup_free_browse : déjà présente, ignorée';
  else
    execute $m0139$
-- Inscription gratuite : un compte complet peut ouvrir l'application et parcourir les profils
-- avant le contrôle de présence. Les actions sensibles restent protégées par les gardes existants.
create or replace function public.complete_onboarding() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me public.profiles;
  v_missing text[] := '{}';
  v_kind text;
begin
  select * into v_me from public.profiles where id = auth.uid();
  if not found then raise exception 'PROFILE_NOT_FOUND'; end if;
  if v_me.status <> 'draft' then return jsonb_build_object('status', v_me.status); end if;

  if v_me.display_name is null then v_missing := v_missing || 'display_name'; end if;
  if v_me.birth_date is null then v_missing := v_missing || 'birth_date'; end if;
  if v_me.gender is null then v_missing := v_missing || 'gender'; end if;
  if v_me.seeking_gender is null then v_missing := v_missing || 'seeking_gender'; end if;
  if v_me.country_code is null then v_missing := v_missing || 'country_code'; end if;
  if v_me.city_id is null then v_missing := v_missing || 'city_id'; end if;
  foreach v_kind in array array['tos', 'privacy', 'community'] loop
    if not coalesce((select c.granted from public.consents c where c.user_id = v_me.id and c.kind = v_kind
                     order by c.created_at desc, c.id desc limit 1), false) then
      v_missing := v_missing || ('consent_' || v_kind);
    end if;
  end loop;
  if not exists (select 1 from auth.users u where u.id = v_me.id and u.phone_confirmed_at is not null) then
    v_missing := v_missing || 'phone_verification';
  end if;
  if array_length(v_missing, 1) > 0 then
    return jsonb_build_object('status', 'incomplete', 'missing', to_jsonb(v_missing));
  end if;

  perform set_config('zaya.internal', '1', true);
  update public.profiles
     set status = 'active', verification_status = 'pending', is_phone_verified = true
   where id = v_me.id;
  perform set_config('zaya.internal', '0', true);
  insert into public.discovery_preferences (user_id) values (v_me.id) on conflict do nothing;
  return jsonb_build_object('status', 'active', 'verification_pending', true);
end;
$$;
$m0139$;
    raise notice '0139_signup_free_browse : appliquée';
  end if;
end $zaya$;

commit;
