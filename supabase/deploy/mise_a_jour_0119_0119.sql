-- ZAYA — MISE À JOUR : migration 0119 (contrôle de présence protégé, langues sans doublon).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'presence_checked_at') then raise exception 'La migration 0099 (contrôle de présence) doit d''abord être appliquée.'; end if;
end $zaya$;

-- ═════════════════════════════ 0119_correctifs_presence_langues.sql
do $zaya$
begin
  if position('new.presence_checked_at := old.presence_checked_at' in pg_get_functiondef('public.profiles_guard()'::regprocedure)) > 0 and not exists (select 1 from public.app_config c cross join lateral jsonb_array_elements_text(c.value) as e(item) where c.key = 'active_languages' and jsonb_typeof(c.value) = 'array' group by e.item having count(*) > 1) then
    raise notice '0119_correctifs_presence_langues : déjà présente, ignorée';
  else
    execute $m0119$
-- 0119 : deux correctifs trouvés en réparant les tests SQL (01/12/2026).
--
-- 1. presence_checked_at (ajoutée en 0099) n'était pas une colonne protégée : un membre pouvait la remplir
--    lui-même par une simple mise à jour de son profil, sans contrôle caméra, sans consentement biométrique et sans
--    trace dans le journal d'audit. Seules les fonctions serveur (complete_presence_check, admin_decide_verification)
--    peuvent désormais la modifier, comme verification_status.
-- 2. 0108 a produit des doublons dans active_languages (["en","en","fr","fr"]) : « select distinct » ne portait que
--    sur la première branche de l'union. La liste est réécrite sans doublon, le français en premier.

create or replace function public.profiles_guard() returns trigger language plpgsql as $$
begin
  if new.birth_date is not null and new.birth_date > (current_date - interval '18 years')::date then
    raise exception 'AGE_MINIMUM_18';
  end if;
  if tg_op = 'INSERT' then
    if auth.uid() is not null and not public.zaya_internal() then
      new.status := 'draft';
      new.is_phone_verified := false;
      new.verification_status := 'not_requested';
      new.account_type := 'candidate';
      new.presence_checked_at := null;
    end if;
    return new;
  end if;
  new.updated_at := now();
  if auth.uid() is not null and not public.zaya_internal() then
    -- Colonnes protégées : seules les fonctions serveur peuvent les changer
    new.is_phone_verified := old.is_phone_verified;
    new.verification_status := old.verification_status;
    new.presence_checked_at := old.presence_checked_at;
    new.account_type := old.account_type;
    new.created_at := old.created_at;
    -- Après l'inscription, date de naissance et genre ne se modifient plus librement
    -- (contrôle d'âge, cohérence du matching) : passer par l'assistance.
    if old.status <> 'draft' then
      new.birth_date := old.birth_date;
      new.gender := old.gender;
      new.seeking_gender := old.seeking_gender;
    end if;
    if new.status <> old.status
       and not (old.status in ('active', 'paused', 'hidden') and new.status in ('active', 'paused', 'hidden')) then
      raise exception 'STATUS_CHANGE_NOT_ALLOWED';
    end if;
  end if;
  return new;
end;
$$;

update public.app_config config
   set value = (
     select coalesce(jsonb_agg(to_jsonb(langs.item)
                               order by case langs.item when 'fr' then 0 when 'en' then 1 else 2 end, langs.first_pos),
                     '["fr", "en"]'::jsonb)
     from (
       select e.item, min(e.pos) as first_pos
       from jsonb_array_elements_text(
              case when jsonb_typeof(config.value) = 'array' then config.value else '[]'::jsonb end
            ) with ordinality as e(item, pos)
       group by e.item
     ) langs
   )
 where config.key = 'active_languages';
$m0119$;
    raise notice '0119_correctifs_presence_langues : appliquée';
  end if;
end $zaya$;

commit;
