-- 0135 : photos et vidéos dans les publications du Foyer (demande du propriétaire, 03/12/2026 : « possible de
-- publier des multimédia »).
--
-- • Bucket privé « community-media » : chaque membre n'envoie que dans son propre dossier (<son id>/…), en JPEG,
--   PNG, WebP ou MP4, 15 Mo au plus par fichier.
-- • Table post_media : jusqu'à community_post_media_max médias par publication (4 par défaut), rattachés une seule
--   fois par l'auteur, juste après la création de la publication (attach_post_media). Aucun accès direct.
-- • Lecture : post_media_for(ids) ne renvoie que les médias des publications visibles par le lecteur
--   (post_visible : publiée, communauté ouverte, auteur actif, pas de blocage ni de masquage) ; la politique de
--   stockage applique la même règle aux fichiers (liens signés de courte durée côté application).
-- • Une publication retirée ou supprimée rend aussitôt ses médias illisibles (post_visible devient faux).
-- • Interrupteur community_media_enabled (vrai) et plafonds dans app_config ; les signalements et la modération des
--   publications s'appliquent aux médias. Pas de modération préalable, comme les photos de profil depuis 0125.

begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('community-media', 'community-media', false, 15728640,
        array['image/jpeg', 'image/png', 'image/webp', 'video/mp4'])
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create table public.post_media (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  storage_path text not null unique,
  kind text not null check (kind in ('image', 'video')),
  width int check (width is null or width between 1 and 10000),
  height int check (height is null or height between 1 and 10000),
  duration_ms int check (duration_ms is null or duration_ms between 0 and 600000),
  position smallint not null default 0 check (position between 0 and 9),
  created_at timestamptz not null default now()
);
create index post_media_post_idx on public.post_media (post_id, position);
alter table public.post_media enable row level security;
revoke all on public.post_media from public, anon, authenticated;

insert into public.app_config (key, value, description, is_public) values
  ('community_media_enabled', 'true', 'Photos et vidéos dans les publications du Foyer (0135)', true),
  ('community_post_media_max', '4', 'Nombre maximal de médias par publication du Foyer', true),
  ('community_video_max_seconds', '60', 'Durée maximale d’une vidéo publiée dans le Foyer, en secondes', true)
on conflict (key) do nothing;

-- Fichier lisible par le membre connecté : média rattaché à une publication qu'il peut voir. Fonction à droits
-- élevés : la politique de stockage ne demande aucun droit sur post_media aux membres (toutes les politiques de
-- lecture du stockage sont évaluées ensemble, y compris pour les photos de profil).
create function public.community_media_readable(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from public.post_media m
    join public.posts p on p.id = m.post_id
    where m.storage_path = p_name
      and public.post_visible(p, auth.uid())
  );
$$;
revoke execute on function public.community_media_readable(text) from public, anon;
grant execute on function public.community_media_readable(text) to authenticated;

-- Envoi : uniquement dans son dossier. Lecture : son dossier, ou un média rattaché à une publication visible.
-- Suppression : son dossier (fichier envoyé puis abandonné si la publication est refusée).
drop policy if exists community_media_insert on storage.objects;
create policy community_media_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'community-media' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists community_media_select on storage.objects;
create policy community_media_select on storage.objects for select to authenticated
  using (
    bucket_id = 'community-media'
    and (
      (storage.foldername(name))[1] = auth.uid()::text
      or public.community_media_readable(name)
    )
  );

drop policy if exists community_media_delete on storage.objects;
create policy community_media_delete on storage.objects for delete to authenticated
  using (bucket_id = 'community-media' and (storage.foldername(name))[1] = auth.uid()::text);

-- Rattache les médias envoyés à une publication de l'auteur, une seule fois, dans l'ordre donné.
-- p_media : [{"path": "<id>/<fichier>", "kind": "image"|"video", "width": …, "height": …, "duration_ms": …}]
create function public.attach_post_media(p_post uuid, p_media jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_item jsonb;
  v_path text;
  v_kind text;
  v_position int := 0;
  v_max int := public.cfg_int('community_post_media_max', 4);
  v_video_max int := public.cfg_int('community_video_max_seconds', 60);
begin
  if v_me is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.cfg_bool('community_media_enabled', true) then raise exception 'MEDIA_DISABLED'; end if;
  if not exists (select 1 from public.posts p where p.id = p_post and p.author_id = v_me and p.status = 'published') then
    raise exception 'POST_NOT_FOUND';
  end if;
  if exists (select 1 from public.post_media m where m.post_id = p_post) then raise exception 'MEDIA_ALREADY_ATTACHED'; end if;
  if coalesce(jsonb_typeof(p_media), '') <> 'array' or jsonb_array_length(p_media) = 0
     or jsonb_array_length(p_media) > v_max then
    raise exception 'INVALID_MEDIA';
  end if;
  for v_item in select value from jsonb_array_elements(p_media) loop
    v_path := v_item ->> 'path';
    v_kind := coalesce(v_item ->> 'kind', 'image');
    if v_path is null or split_part(v_path, '/', 1) <> v_me::text or v_kind not in ('image', 'video')
       or (v_kind = 'video' and coalesce((v_item ->> 'duration_ms')::int, 0) > v_video_max * 1000) then
      raise exception 'INVALID_MEDIA';
    end if;
    if not exists (select 1 from storage.objects o where o.bucket_id = 'community-media' and o.name = v_path) then
      raise exception 'MEDIA_NOT_UPLOADED';
    end if;
    insert into public.post_media (post_id, author_id, storage_path, kind, width, height, duration_ms, position)
    values (p_post, v_me, v_path, v_kind, (v_item ->> 'width')::int, (v_item ->> 'height')::int,
            (v_item ->> 'duration_ms')::int, v_position);
    v_position := v_position + 1;
  end loop;
  return v_position;
end;
$$;

-- Médias des publications visibles par le lecteur (100 publications au plus par appel).
create function public.post_media_for(p_posts uuid[])
returns table (post_id uuid, storage_path text, kind text, width int, height int, duration_ms int, "position" smallint)
language sql stable security definer set search_path = public as $$
  select m.post_id, m.storage_path, m.kind, m.width, m.height, m.duration_ms, m.position
  from public.post_media m
  join public.posts p on p.id = m.post_id
  where auth.uid() is not null
    and cardinality(p_posts) <= 100
    and m.post_id = any (p_posts)
    and public.post_visible(p, auth.uid())
  order by m.post_id, m.position;
$$;

revoke execute on function public.attach_post_media(uuid, jsonb) from public, anon;
revoke execute on function public.post_media_for(uuid[]) from public, anon;
grant execute on function public.attach_post_media(uuid, jsonb) to authenticated;
grant execute on function public.post_media_for(uuid[]) to authenticated;

commit;
