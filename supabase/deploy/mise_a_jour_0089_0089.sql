-- ZAYA — MISE À JOUR : migration 0089 (validation obligatoire des photos avant affichage).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.admin_moderate_photo(uuid,moderation_status,text)') is null then raise exception 'La mise a jour 0032 (moderation des photos) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0089_photos_validation_admin.sql
do $zaya$
begin
  if exists (select 1 from pg_trigger where tgname = 'photos_zz_require_admin_review_trg')
    and to_regprocedure('public.admin_pending_profile_photos(integer)') is not null
    and exists (select 1 from public.app_config where key = 'photo_auto_publish' and value = 'false'::jsonb) then
    raise notice '0089_photos_validation_admin : déjà présente, ignorée';
  else
    execute $m0089$
-- Toutes les photos de profil doivent être validées par la modération avant d'être visibles.
-- Les changements de statut restent réservés à admin_moderate_photo(), qui journalise la décision.

insert into public.app_config (key, value, description, is_public)
values ('photo_auto_publish', 'false'::jsonb,
        'Les photos de profil restent invisibles jusqu’à leur validation par un modérateur', false)
on conflict (key) do update set
  value = excluded.value,
  description = excluded.description,
  is_public = excluded.is_public;

drop trigger if exists photos_zz_auto_publish_trg on public.profile_photos;

create or replace function public.photos_require_admin_review() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('zaya.internal', true), '0') = '1' then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.moderation := 'pending';
    return new;
  end if;

  if new.moderation is distinct from old.moderation then
    raise exception 'PHOTO_MODERATION_ADMIN_REQUIRED';
  end if;
  return new;
end;
$$;

drop trigger if exists photos_zz_require_admin_review_trg on public.profile_photos;
create trigger photos_zz_require_admin_review_trg
  before insert or update of moderation on public.profile_photos
  for each row execute function public.photos_require_admin_review();

revoke execute on function public.photos_require_admin_review() from public, anon, authenticated;

create or replace function public.photo_is_viewable(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.profile_photos ph
    where ph.storage_path = p_path
      and (
        (ph.moderation = 'pending'
          and public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]))
        or public.photo_access(ph, auth.uid()) = 'original'
      )
  );
$$;

create function public.can_moderate_profile_photos() returns boolean
language sql stable security definer set search_path = public as $$
  select public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]);
$$;

create function public.admin_pending_profile_photos(p_limit int default 100)
returns table (photo_id uuid, user_id uuid, display_name text, storage_path text, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.auth_is_staff(array['super_admin', 'admin', 'moderator']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;
  return query
    select ph.id, ph.user_id, p.display_name, ph.storage_path, ph.created_at
    from public.profile_photos ph
    join public.profiles p on p.id = ph.user_id
    where ph.moderation = 'pending'
    order by ph.created_at asc
    limit greatest(1, least(coalesce(p_limit, 100), 200));
end;
$$;

revoke execute on function public.can_moderate_profile_photos() from public, anon;
revoke execute on function public.admin_pending_profile_photos(int) from public, anon;
grant execute on function public.can_moderate_profile_photos() to authenticated;
grant execute on function public.admin_pending_profile_photos(int) to authenticated;

-- Les images précédemment auto-publiées repassent en attente pour un contrôle initial par l'équipe.
-- Les fichiers ne sont pas supprimés ; admin_moderate_photo() rétablit la visibilité après revue.
select set_config('zaya.internal', '1', true);
update public.profile_photos set moderation = 'pending' where moderation = 'approved';
select set_config('zaya.internal', '0', true);
$m0089$;
    raise notice '0089_photos_validation_admin : appliquée';
  end if;
end $zaya$;

commit;
