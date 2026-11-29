-- ZAYA — MISE À JOUR : migration 0094 (sessions et appareils connectes du membre).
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

-- ═════════════════════════════ 0094_sessions_appareils_securite.sql
do $zaya$
begin
  if to_regprocedure('public.my_auth_device_sessions()') is not null then
    raise notice '0094_sessions_appareils_securite : déjà présente, ignorée';
  else
    execute $m0094$
-- Inventaire des sessions propres au membre connecté, à partir des sessions Supabase Auth.
-- Aucun accès direct à auth.sessions n'est accordé au client ; l'RPC ne retourne que les lignes de auth.uid().

create or replace function public.my_auth_device_sessions()
returns table (
  session_id text,
  started_at timestamptz,
  last_active_at timestamptz,
  user_agent text,
  ip_address text,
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
    nullif(s.user_agent, ''),
    host(s.ip),
    coalesce(s.id::text = (auth.jwt() ->> 'session_id'), false)
  from auth.sessions as s
  where s.user_id = auth.uid()
    and (s.not_after is null or s.not_after > now())
  order by greatest(s.updated_at, coalesce(s.refreshed_at, s.updated_at)) desc
  limit 20;
$function$;

revoke all on function public.my_auth_device_sessions() from public, anon;
grant execute on function public.my_auth_device_sessions() to authenticated;
$m0094$;
    raise notice '0094_sessions_appareils_securite : appliquée';
  end if;
end $zaya$;

commit;
