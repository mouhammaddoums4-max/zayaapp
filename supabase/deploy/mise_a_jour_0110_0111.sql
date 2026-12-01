-- ZAYA — MISE À JOUR : migrations 0110 et 0111 (presence dans Pour toi et fil officiel ZAYA).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regprocedure('public.discovery_feed(integer)') is null or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'show_online') then raise exception 'Le fil de decouverte et le reglage de presence doivent d''abord etre installes.'; end if;
  if to_regclass('public.system_notifications') is null or to_regclass('public.system_notification_reads') is null or to_regprocedure('public.my_notifications(integer)') is null then raise exception 'La migration 0083 (notifications systeme) doit d''abord etre appliquee.'; end if;
end $zaya$;

-- ═════════════════════════════ 0110_presence_decouverte.sql
do $zaya$
begin
  if to_regprocedure('public.my_online_discovery_profiles()') is not null then
    raise notice '0110_presence_decouverte : déjà présente, ignorée';
  else
    execute $m0110$
-- Présence dans « Pour toi » : ne renvoyer que les identifiants des profils déjà
-- éligibles à la découverte, actifs récemment, et visibles selon le réglage show_online.
create function public.my_online_discovery_profiles()
returns setof uuid
language sql stable security definer set search_path = public as $$
  select candidate.id
  from public.discovery_feed(50) feed
  join public.profiles me on me.id = auth.uid()
  join public.profiles candidate on candidate.id = feed.id
  where me.show_online
    and candidate.show_online
    and candidate.last_active_at > now() - make_interval(mins => public.cfg_int('online_window_minutes', 5))
  order by candidate.last_active_at desc
  limit 50;
$$;

revoke execute on function public.my_online_discovery_profiles() from public, anon;
grant execute on function public.my_online_discovery_profiles() to authenticated;
$m0110$;
    raise notice '0110_presence_decouverte : appliquée';
  end if;
end $zaya$;

-- ═════════════════════════════ 0111_fil_officiel_zaya.sql
do $zaya$
begin
  if exists (select 1 from public.system_notifications where created_by is null and kind = 'announcement' and title = 'Bienvenue sur ZAYA / Welcome to ZAYA') then
    raise notice '0111_fil_officiel_zaya : déjà présente, ignorée';
  else
    execute $m0111$
-- Fil officiel dans la messagerie : les annonces publiées sont aussi lisibles comme des messages ZAYA.
-- L'entrée système de bienvenue est le seul message sans auteur admin.
alter table public.system_notifications alter column created_by drop not null;

create unique index if not exists system_notifications_zaya_welcome_uniq
  on public.system_notifications (title)
  where created_by is null and kind = 'announcement';

insert into public.system_notifications (kind, title, body, target_url, starts_at, status, created_by)
values (
  'announcement',
  'Bienvenue sur ZAYA / Welcome to ZAYA',
  $welcome$Bienvenue dans ZAYA 💗
Votre espace est prêt. Complétez votre profil et découvrez des personnes qui souhaitent construire une relation sérieuse. Les actualités et informations de l’équipe ZAYA apparaîtront ici.

Welcome to ZAYA 💗
Your space is ready. Complete your profile and discover people looking for a serious relationship. ZAYA team news and updates will appear here.$welcome$,
  null,
  now(),
  'published',
  null
)
on conflict do nothing;
$m0111$;
    raise notice '0111_fil_officiel_zaya : appliquée';
  end if;
end $zaya$;

commit;
