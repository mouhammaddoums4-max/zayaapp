-- 0154 : icône d'anniversaire sur la fiche d'un profil (menu Mariage / Découverte).
-- Demande du propriétaire (09/12/2026) : « icône anniversaire sur le profil de la personne dans le menu mariage ».
-- get_profile expose deux champs supplémentaires : is_birthday (c'est l'anniversaire de la personne aujourd'hui et
-- elle partage sa date) et birthday_wished (le membre courant a déjà souhaité cette année). L'application affiche
-- alors un gâteau et le bouton « Souhaiter un joyeux anniversaire » (send_birthday_wish de 0152 : sans match, 1×/an).
-- Repris de 0086 avec les deux champs ajoutés ; tout le reste est inchangé.

create or replace function public.get_profile(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_p public.profiles;
  v_s public.profile_sensitive;
  v_is_self boolean;
  v_matched boolean;
  v_is_birthday boolean;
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

  -- Anniversaire aujourd'hui, uniquement pour une autre personne qui partage sa date.
  v_is_birthday := (not v_is_self)
    and coalesce(v_p.birthday_sharing_enabled, false)
    and v_p.birth_date is not null
    and to_char(v_p.birth_date, 'MM-DD') = to_char(current_date, 'MM-DD');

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
    'is_birthday', v_is_birthday,
    'birthday_wished', v_is_birthday and exists (
      select 1 from public.birthday_peer_wishes w
      where w.from_user = v_me and w.to_user = p_id
        and w.wished_year = extract(year from current_date)::int
    ),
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
