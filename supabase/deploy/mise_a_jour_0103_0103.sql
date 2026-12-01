-- ZAYA — MISE À JOUR : migration 0103 (indicateurs agrégés du tableau de bord admin).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.admin_permissions()') is null or to_regclass('public.profile_views') is null then raise exception 'La sécurité admin 0101 et les tables de profils 0001 doivent d''abord être appliquées.'; end if;
end $zaya$;

-- ═════════════════════════════ 0103_admin_dashboard_metrics.sql
do $zaya$
begin
  if to_regprocedure('public.admin_dashboard_snapshot()') is not null then
    raise notice '0103_admin_dashboard_metrics : déjà présente, ignorée';
  else
    execute $m0103$
-- Indicateurs d'administration agrégés, sans informations de profil ou données sensibles.
create or replace function public.admin_dashboard_snapshot() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_result jsonb;
begin
  if auth.uid() is null or not public.auth_is_staff(array['super_admin', 'admin']::public.staff_role[]) then
    raise exception 'FORBIDDEN';
  end if;

  select jsonb_build_object(
    'users', jsonb_build_object(
      'total', (select count(*) from public.profiles),
      'active', (select count(*) from public.profiles where status = 'active'),
      'new_7d', (select count(*) from public.profiles where created_at >= now() - interval '7 days')
    ),
    'matches', jsonb_build_object(
      'active', (select count(*) from public.matches where ended_at is null),
      'new_7d', (select count(*) from public.matches where created_at >= now() - interval '7 days')
    ),
    'views_7d', (select count(*) from public.profile_views where viewed_at >= now() - interval '7 days'),
    'pending_photos', (select count(*) from public.profile_photos where moderation = 'pending'),
    'open_reports', (select count(*) from public.reports where status in ('open', 'in_review')),
    'active_events', (select count(*) from public.zaya_events where status = 'published' and starts_at >= now()),
    'active_notifications', (select count(*) from public.system_notifications
      where status = 'published' and starts_at <= now() and (ends_at is null or ends_at > now())),
    'active_campaigns', (select count(*) from public.ad_campaigns
      where status = 'active' and starts_at <= now() and ends_at > now()),
    'activity', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'day', to_char(d.day, 'YYYY-MM-DD'),
        'new_members', (select count(*) from public.profiles p where p.created_at >= d.day and p.created_at < d.day + interval '1 day'),
        'matches', (select count(*) from public.matches m where m.created_at >= d.day and m.created_at < d.day + interval '1 day'),
        'profile_views', (select count(*) from public.profile_views v where v.viewed_at >= d.day and v.viewed_at < d.day + interval '1 day')
      ) order by d.day), '[]'::jsonb)
      from generate_series(current_date - 6, current_date, interval '1 day') as d(day)
    )
  ) into v_result;
  return v_result;
end;
$$;
revoke execute on function public.admin_dashboard_snapshot() from public, anon;
grant execute on function public.admin_dashboard_snapshot() to authenticated;
$m0103$;
    raise notice '0103_admin_dashboard_metrics : appliquée';
  end if;
end $zaya$;

commit;
