-- ZAYA — MISE À JOUR : migration 0097 (reparation du depot prive des selfies de verification).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('storage.buckets') is null or to_regclass('storage.objects') is null then raise exception 'Supabase Storage doit d''abord etre active.'; end if;
end $zaya$;

-- ═════════════════════════════ 0097_storage_verification_owner_upload.sql
do $zaya$
begin
  if exists (select 1 from storage.buckets where id = 'verification' and public = false
      and file_size_limit = 10485760 and allowed_mime_types = array['image/jpeg']::text[])
    and exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
      and policyname = 'verification_owner_insert' and position('verification' in coalesce(with_check, '')) > 0
      and position('auth.uid' in coalesce(with_check, '')) > 0) then
    raise notice '0097_storage_verification_owner_upload : déjà présente, ignorée';
  else
    execute $m0097$
-- Répare le dépôt des selfies sans rendre le bucket public ni autoriser l'accès aux dossiers d'autres membres.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('verification', 'verification', false, 10485760, array['image/jpeg']::text[])
on conflict (id) do update set
  name = excluded.name,
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists verification_owner_insert on storage.objects;
create policy verification_owner_insert
on storage.objects for insert to authenticated
with check (
  bucket_id = 'verification'
  and (storage.foldername(name))[1] = (select auth.uid()::text)
);
$m0097$;
    raise notice '0097_storage_verification_owner_upload : appliquée';
  end if;
end $zaya$;

commit;
