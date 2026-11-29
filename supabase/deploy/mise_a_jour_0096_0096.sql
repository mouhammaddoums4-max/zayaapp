-- ZAYA — MISE À JOUR : migration 0096 (ville et appareil de chaque session, sans GPS en arriere-plan).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('auth.sessions') is null then raise exception 'Les sessions Supabase Auth ne sont pas disponibles sur ce projet.'; end if;
end $zaya$;

-- ═════════════════════════════ 0096_localisation_ville_appareils.sql
do $zaya$
begin
  if to_regprocedure('public.update_my_device_presence(text,text)') is not null
    and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'member_device_presence' and column_name = 'city') then
    raise notice '0096_localisation_ville_appareils : déjà présente, ignorée';
  else
    execute $m0096$
-- Localisation de sécurité ponctuelle : seul le modèle simplifié et la ville sont conservés par ZAYA.
-- Le géocodeur fourni par la plateforme peut traiter brièvement la position ; aucune coordonnée n'est envoyée à ZAYA.

create table if not exists public.member_device_presence (
  session_id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  device_label text not null check (length(device_label) between 1 and 100),
  city text check (city is null or length(city) <= 120),
  updated_at timestamptz not null default now()
);

alter table public.member_device_presence enable row level security;
revoke all on public.member_device_presence from public, anon, authenticated;

create or replace function public.update_my_device_presence(p_device_label text, p_city text)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_user_id uuid := auth.uid();
  v_session_id text := auth.jwt() ->> 'session_id';
begin
  if v_user_id is null or v_session_id is null then
    raise exception 'NOT_AUTHENTICATED';
  end if;
  if length(btrim(coalesce(p_device_label, ''))) not between 1 and 100 then
    raise exception 'INVALID_DEVICE_LABEL';
  end if;
  if length(coalesce(p_city, '')) > 120 then
    raise exception 'INVALID_DEVICE_CITY';
  end if;
  if not exists (
    select 1 from auth.sessions s
    where s.id::text = v_session_id and s.user_id = v_user_id
      and (s.not_after is null or s.not_after > now())
  ) then
    raise exception 'SESSION_NOT_FOUND';
  end if;

  -- Les métadonnées des sessions révoquées/expirées sont purgées à la prochaine ouverture.
  delete from public.member_device_presence d
  where d.user_id = v_user_id
    and not exists (
      select 1 from auth.sessions s
      where s.id::text = d.session_id and s.user_id = v_user_id
        and (s.not_after is null or s.not_after > now())
    );

  insert into public.member_device_presence(session_id, user_id, device_label, city, updated_at)
  values (v_session_id, v_user_id, btrim(p_device_label), nullif(btrim(coalesce(p_city, '')), ''), now())
  on conflict (session_id) do update set
    user_id = excluded.user_id,
    device_label = excluded.device_label,
    city = excluded.city,
    updated_at = excluded.updated_at;
end;
$function$;

drop function if exists public.my_auth_device_sessions();
create function public.my_auth_device_sessions()
returns table (
  session_id text,
  started_at timestamptz,
  last_active_at timestamptz,
  device_label text,
  city text,
  is_current boolean
)
language sql
stable
security definer
set search_path = public
as $function$
  select
    s.id::text,
    s.created_at,
    greatest(s.updated_at, coalesce(s.refreshed_at, s.updated_at)),
    d.device_label,
    d.city,
    coalesce(s.id::text = (auth.jwt() ->> 'session_id'), false)
  from auth.sessions as s
  left join public.member_device_presence as d
    on d.session_id = s.id::text and d.user_id = s.user_id
  where s.user_id = auth.uid()
    and (s.not_after is null or s.not_after > now())
  order by greatest(s.updated_at, coalesce(s.refreshed_at, s.updated_at)) desc
  limit 20;
$function$;

revoke all on function public.update_my_device_presence(text, text) from public, anon;
revoke all on function public.my_auth_device_sessions() from public, anon;
grant execute on function public.update_my_device_presence(text, text) to authenticated;
grant execute on function public.my_auth_device_sessions() to authenticated;
$m0096$;
    raise notice '0096_localisation_ville_appareils : appliquée';
  end if;
end $zaya$;

commit;
