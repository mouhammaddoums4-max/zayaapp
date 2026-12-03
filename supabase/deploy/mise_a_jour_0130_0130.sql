-- ZAYA — MISE À JOUR : migration 0130 (photos publiées sans modération, contrôle caméra conservé).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if not exists (select 1 from pg_trigger where tgname = 'photos_zz_require_admin_review_trg') then raise exception 'La migration 0089 (garde des photos) doit d''abord être appliquée.'; end if;
end $zaya$;

-- ═════════════════════════════ 0130_photos_publiees_sans_moderation.sql
do $zaya$
begin
  if exists (select 1 from public.app_config where key = 'photo_auto_publish' and value = 'true'::jsonb) and exists (select 1 from pg_trigger where tgname = 'photos_after_change_trg' and (tgtype & 4) <> 0) then
    raise notice '0130_photos_publiees_sans_moderation : déjà présente, ignorée';
  else
    execute $m0130$
-- 0130 (appliquée en ligne le 02/12/2026 sous le numéro 0125) : photos publiées sans modération (décision du propriétaire du 02/12/2026 : « les photos sont automatiquement
-- validées, pas de vérification »). Le contrôle de présence par caméra à l'inscription est CONSERVÉ (0099) :
-- un profil devient visible dès qu'il a passé ce contrôle et compte au moins min_profile_photos photos.
--
-- 1. Toute nouvelle photo est publiée à l'envoi (photo_auto_publish = true). Un membre ne peut toujours pas changer
--    lui-même l'état d'une photo ; l'équipe garde la possibilité d'en retirer une (admin_moderate_photo), par exemple
--    après un signalement.
-- 2. Le recalcul de la validation du profil se fait aussi à l'ajout d'une photo (jusqu'ici seulement à la
--    modération ou à la suppression).
-- 3. Les photos encore en attente sont publiées ; les profils complets deviennent visibles.

update public.app_config
   set value = 'true'::jsonb,
       description = 'Les photos de profil sont publiées dès l’envoi, sans examen par l’équipe (0130)'
 where key = 'photo_auto_publish';

create or replace function public.photos_require_admin_review() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('zaya.internal', true), '0') = '1' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.moderation := case when public.cfg_bool('photo_auto_publish', true) then 'approved' else 'pending' end;
    return new;
  end if;

  if new.moderation is distinct from old.moderation then
    raise exception 'PHOTO_MODERATION_ADMIN_REQUIRED';
  end if;
  return new;
end;
$$;
revoke execute on function public.photos_require_admin_review() from public, anon, authenticated;

drop trigger if exists photos_after_change_trg on public.profile_photos;
create trigger photos_after_change_trg after insert or delete or update of moderation on public.profile_photos
  for each row execute function public.photos_after_change();

do $$
declare
  v_count int;
begin
  perform set_config('zaya.internal', '1', true);
  update public.profile_photos set moderation = 'approved' where moderation = 'pending';
  get diagnostics v_count = row_count;
  perform set_config('zaya.internal', '0', true);
  if v_count > 0 then
    perform public.write_audit('photo.auto_published_backlog', 'profile_photos', null, null,
      jsonb_build_object('photos', v_count), 'Décision du propriétaire : photos publiées sans modération (0130)');
  end if;
end $$;
$m0130$;
    raise notice '0130_photos_publiees_sans_moderation : appliquée';
  end if;
end $zaya$;

commit;
