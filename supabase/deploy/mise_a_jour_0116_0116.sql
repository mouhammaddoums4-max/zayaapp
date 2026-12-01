-- ZAYA — MISE À JOUR : migration 0116 (tarifs Premium et Boost en GNF).
-- FICHIER GÉNÉRÉ par supabase/deploy/build_mise_a_jour.mjs : ne pas le modifier à la main.
--
-- Utilisation : Supabase > SQL Editor > New query, coller TOUT le contenu, puis « Run ».
-- Une seule transaction : en cas d’erreur, rien n’est modifié. Chaque migration déjà présente est ignorée
-- (voir les notes « déjà présente » dans les résultats) : le fichier peut être rejoué sans risque.

begin;

do $zaya$
begin
  if to_regclass('public.premium_plans') is null or to_regclass('public.app_config') is null then raise exception 'Les formules Premium (0022) et la configuration ZAYA doivent d''abord etre installees.'; end if;
  if (select count(*) from public.premium_plans where code in ('week', 'month', 'quarter')) <> 3 then raise exception 'Les trois formules Premium (semaine, mois, trimestre) doivent etre presentes.'; end if;
end $zaya$;

-- ═════════════════════════════ 0116_tarifs_boost_premium.sql
do $zaya$
begin
  if (select count(*) from public.premium_plans where (code = 'week' and price_gnf = 6250) or (code = 'month' and price_gnf = 25000) or (code = 'quarter' and price_gnf = 75000)) = 3 and exists (select 1 from public.app_config where key = 'boost_offer_price_gnf' and value = '5000'::jsonb) and exists (select 1 from public.app_config where key = 'boost_offer_enabled' and value = 'true'::jsonb) and exists (select 1 from public.app_config where key = 'premium_offers_enabled' and value = 'true'::jsonb) then
    raise notice '0116_tarifs_boost_premium : déjà présente, ignorée';
  else
    execute $m0116$
-- Tarifs décidés par la propriétaire le 01/12/2026.
-- Calcul Premium : mois = 30 jours, semaine = 1/4 du tarif mensuel, trimestre = 3 mois.
-- Les offres sont publiées ; les achats restent fermés tant qu'un parcours de paiement dédié
-- Premium/Boost n'a pas été configuré. Le paiement Djomy actuel est limité aux billets d'événement.

with plan_updates as (
  update public.premium_plans
     set price_gnf = case code
         when 'week' then 6250
         when 'month' then 25000
         when 'quarter' then 75000
         else price_gnf
       end,
         active = true,
         updated_at = now()
   where code in ('week', 'month', 'quarter')
  returning code
), config_updates as (
  insert into public.app_config (key, value, description, is_public)
  values
    ('boost_offer_price_gnf', '5000'::jsonb, 'Prix affiché de l’offre Boost, en GNF.', true),
    ('boost_offer_enabled', 'true'::jsonb, 'Affiche l’offre Boost dans l’application.', true),
    ('premium_offers_enabled', 'true'::jsonb, 'Affiche les formules Premium et leurs tarifs.', true)
  on conflict (key) do update
    set value = excluded.value,
        description = excluded.description,
        is_public = excluded.is_public,
        updated_at = now()
  returning key
)
select (select count(*) from plan_updates) as premium_plans_updated,
       (select count(*) from config_updates) as public_prices_updated;
$m0116$;
    raise notice '0116_tarifs_boost_premium : appliquée';
  end if;
end $zaya$;

commit;
