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
