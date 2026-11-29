-- ZAYA — MISE À JOUR : migration 0086 (intentions de mariage détaillées dans les profils).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.get_profile(uuid)') is null then raise exception 'La base ZAYA doit d''abord etre installee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0086_intentions_mariage_detail.sql
do $zaya$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'marriage_plan_timing') then
    raise notice '0086_intentions_mariage_detail : déjà présente, ignorée';
  else
    execute $m0086$
-- Intentions de mariage détaillées, alignées sur les choix affichés dans le profil.
alter table public.profiles
  add column if not exists marriage_get_to_know_timing text
    check (marriage_get_to_know_timing in ('1_2_months', '3_4_months', '4_12_months', '1_2_years')),
  add column if not exists marriage_family_involvement text
    check (marriage_family_involvement in ('immediately', 'together', 'later')),
  add column if not exists marriage_plan_timing text
    check (marriage_plan_timing in ('1_2_months', '3_4_months', '4_12_months', '1_2_years', '3_4_years', 'over_4_years', 'together')),
  add column if not exists marriage_intention_note text
    check (char_length(marriage_intention_note) <= 500);

create or replace function public.sync_marriage_intention_horizon()
returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.marriage_plan_timing is not null then
      new.marriage_horizon := case new.marriage_plan_timing
        when '1_2_months' then 'soon'::public.marriage_horizon
        when '3_4_months' then 'few_months'::public.marriage_horizon
        when '4_12_months' then 'few_months'::public.marriage_horizon
        when '1_2_years' then 'medium_term'::public.marriage_horizon
        when '3_4_years' then 'medium_term'::public.marriage_horizon
        else 'no_date'::public.marriage_horizon
      end;
    elsif new.marriage_horizon is not null then
      new.marriage_plan_timing := case new.marriage_horizon
        when 'soon' then '1_2_months'
        when 'few_months' then '4_12_months'
        when 'medium_term' then '1_2_years'
        else 'together'
      end;
    end if;
  elsif new.marriage_plan_timing is distinct from old.marriage_plan_timing then
    if new.marriage_plan_timing is null then
      new.marriage_horizon := null;
    else
      new.marriage_horizon := case new.marriage_plan_timing
        when '1_2_months' then 'soon'::public.marriage_horizon
        when '3_4_months' then 'few_months'::public.marriage_horizon
        when '4_12_months' then 'few_months'::public.marriage_horizon
        when '1_2_years' then 'medium_term'::public.marriage_horizon
        when '3_4_years' then 'medium_term'::public.marriage_horizon
        else 'no_date'::public.marriage_horizon
      end;
    end if;
  elsif new.marriage_horizon is distinct from old.marriage_horizon then
    new.marriage_plan_timing := case new.marriage_horizon
      when 'soon' then '1_2_months'
      when 'few_months' then '4_12_months'
      when 'medium_term' then '1_2_years'
      when 'no_date' then 'together'
      else null
    end;
  end if;
  return new;
end;
$$;

create trigger profiles_sync_marriage_intention_horizon
before insert or update of marriage_horizon, marriage_plan_timing on public.profiles
for each row execute function public.sync_marriage_intention_horizon();

-- Étend la fiche existante sans changer ses règles de confidentialité ni d'accès aux photos.
create or replace function public.get_profile(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_p public.profiles;
  v_s public.profile_sensitive;
  v_is_self boolean;
  v_matched boolean;
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into v_p from public.profiles where id = p_id;
  if not found then raise exception 'PROFILE_NOT_FOUND'; end if;
  v_is_self := v_me = p_id;
  v_matched := exists (
    select 1 from public.matches m
    where m.user_a = least(v_me, p_id) and m.user_b = greatest(v_me, p_id) and m.ended_at is null
  );
  if not v_is_self then
    if public.blocked_between(v_me, p_id) then raise exception 'PROFILE_NOT_FOUND'; end if;
    if not (v_matched and v_p.status in ('active', 'paused')) and not public.is_discoverable(p_id) then
      raise exception 'PROFILE_NOT_FOUND';
    end if;
  end if;
  select * into v_s from public.profile_sensitive where user_id = p_id;

  return jsonb_build_object(
    'id', v_p.id,
    'display_name', v_p.display_name,
    'age', public.age_of(v_p.birth_date),
    'gender', v_p.gender,
    'city', (select name from public.cities where id = v_p.city_id),
    'country_code', v_p.country_code,
    'bio', v_p.bio,
    'marital_status', v_p.marital_status,
    'children_count', v_p.children_count,
    'marriage_horizon', v_p.marriage_horizon,
    'marriage_get_to_know_timing', v_p.marriage_get_to_know_timing,
    'marriage_family_involvement', v_p.marriage_family_involvement,
    'marriage_plan_timing', v_p.marriage_plan_timing,
    'marriage_intention_note', v_p.marriage_intention_note,
    'profession', coalesce((select label_fr from public.professions where id = v_p.profession_id), v_p.profession_other),
    'education_level', v_p.education_level,
    'height_cm', v_p.height_cm,
    'languages', to_jsonb(v_p.languages),
    'interests', to_jsonb(v_p.interests),
    'is_verified', v_p.verification_status = 'approved',
    'is_phone_verified', v_p.is_phone_verified,
    'is_premium', public.is_premium(p_id),
    'confession', case when v_is_self or coalesce(v_s.show_confession, false) then v_s.confession end,
    'ethnic_group', case when v_is_self or coalesce(v_s.show_ethnic_group, false)
      then coalesce((select label_fr from public.ethnic_groups where id = v_s.ethnic_group_id), v_s.ethnic_other) end,
    'matched', v_matched,
    'photos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', ph.id,
        'visibility', ph.visibility,
        'access', a.access,
        'path', case when a.access = 'original' then ph.storage_path end,
        'blur_path', case when a.access = 'blurred' then ph.blur_path end
      ) order by ph.position)
      from public.profile_photos ph
      cross join lateral (select public.photo_access(ph, v_me) as access) a
      where ph.user_id = p_id and (v_is_self or ph.moderation = 'approved')
    ), '[]'::jsonb)
  );
end;
$$;
$m0086$;
    raise notice '0086_intentions_mariage_detail : appliquée';
  end if;
end $zaya$;

commit;
